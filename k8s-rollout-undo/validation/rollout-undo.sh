#!/usr/bin/env bash
# Validation for the k8s-rollout-undo lesson (run by the lab executor).
#
#   0  every check passes
#   1  no deployment/web, or the rollout is not finished (pods not Ready)
#   2  the Deployment does not run v1 (APP_VERSION in the pod template is not v1)
#   3  the running ReplicaSet is not the old one reused by an undo: no
#      revision-history annotation, revision is not the highest, or two
#      ReplicaSets exist for the same pod template
#   9  tool error
#
# Usage: rollout-undo.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}
# Rolling out two nginx pods takes a few tens of seconds on a fresh cluster;
# with the shorter wait of the negative runs a healthy Deployment would wrongly
# return 1.
(( WAIT < 90 )) && WAIT=90
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

kubectl -n "$NS" get deployment web >/dev/null 2>&1 || bad "deployment/web not found" 1

# Rollout finished: the controller has seen the latest generation, and every
# replica is updated and Ready, with no old pod left.
deadline=$((SECONDS + WAIT)); st=""
while (( SECONDS < deadline )); do
    st=$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.generation} {.status.observedGeneration} {.spec.replicas} {.status.replicas} {.status.updatedReplicas} {.status.readyReplicas}' 2>/dev/null)
    read -r gen obs want cur upd rdy <<<"$st"
    [[ -n "${rdy:-}" && "$obs" == "$gen" && "$cur" == "$want" && "$upd" == "$want" && "$rdy" == "$want" ]] && break
    st=""
    sleep 2
done
[[ -n "$st" ]] || bad "deployment/web has not finished rolling out after ${WAIT}s" 1
ok "deployment/web rolled out, $want/$want pods Ready"

ver=$(kubectl -n "$NS" get deployment web -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="APP_VERSION")].value}')
[[ "$ver" == "v1" ]] || bad "deployment/web runs APP_VERSION=${ver:-<empty>}, not v1" 2
ok "deployment/web runs APP_VERSION=v1"

# ReplicaSet table: revision, revision-history, APP_VERSION, replicas.
rows=$(kubectl -n "$NS" get rs -l app=web -o jsonpath='{range .items[*]}{.metadata.annotations.deployment\.kubernetes\.io/revision}{"|"}{.metadata.annotations.deployment\.kubernetes\.io/revision-history}{"|"}{.spec.template.spec.containers[0].env[0].value}{"|"}{.spec.replicas}{"\n"}{end}')
[[ -n "$rows" ]] || bad "no ReplicaSet of deployment/web found" 3

nrs=$(grep -c . <<<"$rows")
nver=$(cut -d'|' -f3 <<<"$rows" | sort -u | grep -c .)
[[ "$nrs" == "$nver" ]] || bad "$nrs ReplicaSets for $nver pod templates: undo created a new ReplicaSet instead of reusing one" 3
ok "$nrs ReplicaSets for $nver pod templates, no duplicate template"

drev=$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}')
maxrev=$(cut -d'|' -f1 <<<"$rows" | sort -n | tail -1)
cur=$(awk -F'|' '$3=="v1"' <<<"$rows")
crev=$(cut -d'|' -f1 <<<"$cur"); chist=$(cut -d'|' -f2 <<<"$cur")
[[ "$crev" == "$maxrev" && "$crev" == "$drev" ]] \
    || bad "ReplicaSet v1 has revision $crev, Deployment has $drev, highest is $maxrev" 3
ok "ReplicaSet v1 has the highest revision ($crev), same as the Deployment"
[[ -n "$chist" ]] || bad "ReplicaSet v1 has no revision-history: never reused by an undo" 3
ok "ReplicaSet v1 has revision-history $chist"

printf 'checks=%d\n' "$checks"
exit 0
