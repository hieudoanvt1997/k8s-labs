#!/usr/bin/env bash
# Self-check for the rollout-undo lab: does Deployment web run the version you
# expect, fully rolled out, and which ReplicaSet and revision number carry it?
#
#   validation/check.sh v1     # the goal of the lab: web is back on v1
#   validation/check.sh v2
#
# Prints one OK or NOT YET line per check, a hint under each NOT YET, and exits
# non-zero until all pass: 1 no deployment/web or rollout not finished,
# 2 the pod template has another APP_VERSION, 3 the ReplicaSet of that version
# does not carry the Deployment's revision (or there are two of them).
set -uo pipefail
ver=${1:?usage: check.sh <v1|v2> [namespace]}
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

if ! k get deployment web >/dev/null 2>&1; then
    echo "NOT YET  no deployment/web in this namespace"
    echo "hint     kubectl apply -f manifests/web-v1.yaml"
    exit 1
fi

# Right after an apply or an undo the rollout takes a few seconds: retry up to
# about 30 seconds before calling it unfinished.
want="" upd="" rdy=""
for _ in $(seq 15); do
    read -r gen obs want cur upd rdy <<<"$(k get deployment web -o jsonpath=\
'{.metadata.generation} {.status.observedGeneration} {.spec.replicas} '\
'{.status.replicas} {.status.updatedReplicas} {.status.readyReplicas}')"
    [[ -n "${rdy:-}" && "$obs" == "$gen" && "$cur" == "$want" \
       && "$upd" == "$want" && "$rdy" == "$want" ]] && break
    rdy=""
    sleep 2
done
if [[ -z "$rdy" ]]; then
    echo "NOT YET  deployment/web is still rolling out: ${upd:-0} of $want pods updated"
    echo "hint     kubectl rollout status deployment/web, then run this check again"
    exit 1
fi
echo "OK       deployment/web rolled out: $want of $want pods updated and Ready"

got=$(k get deployment web \
      -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="APP_VERSION")].value}')
if [[ "$got" != "$ver" ]]; then
    echo "NOT YET  pod template of deployment/web has APP_VERSION=${got:-<none>}, expected $ver"
    echo "hint     kubectl rollout history deployment/web: find the revision whose"
    echo "hint     CHANGE-CAUSE is APP_VERSION=$ver, then"
    echo "hint     kubectl rollout undo deployment/web --to-revision=<that revision>"
    exit 2
fi
echo "OK       pod template of deployment/web has APP_VERSION=$ver"

# One row per ReplicaSet: name|revision|revision-history|APP_VERSION
rows=$(k get rs -l app=web -o jsonpath='{range .items[*]}{.metadata.name}{"|"}'\
'{.metadata.annotations.deployment\.kubernetes\.io/revision}{"|"}'\
'{.metadata.annotations.deployment\.kubernetes\.io/revision-history}{"|"}'\
'{.spec.template.spec.containers[0].env[0].value}{"\n"}{end}')
mine=$(awk -F'|' -v v="$ver" '$4 == v' <<<"$rows")
drev=$(k get deployment web \
       -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}')
maxrev=$(cut -d'|' -f2 <<<"$rows" | sort -n | tail -1)
if [[ $(grep -c . <<<"$mine") -ne 1 ]]; then
    echo "NOT YET  expected one ReplicaSet with APP_VERSION=$ver, found $(grep -c . <<<"$mine")"
    echo "hint     kubectl rollout history deployment/web shows one revision per ReplicaSet"
    exit 3
fi
IFS='|' read -r name rev hist _ <<<"$mine"
if [[ "$rev" != "$drev" || "$rev" != "$maxrev" ]]; then
    echo "NOT YET  ReplicaSet $name has revision $rev, deployment/web has $drev"
    echo "hint     kubectl rollout status deployment/web, then run this check again"
    exit 3
fi
echo "OK       ReplicaSet $name runs $ver at revision $rev, the highest" \
     "(earlier: ${hist:-none})"
exit 0
