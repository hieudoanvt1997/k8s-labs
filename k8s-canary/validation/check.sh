#!/usr/bin/env bash
# Self-check for the canary lab: does web-canary get the share of new
# connections you want? Run it in the lab namespace.
#
#   validation/check.sh 10     # goal: web-canary gets 10% of new connections
#
# No field holds that share. kube-proxy writes one branch per ready endpoint of
# Service web and every branch gets 1/N of new connections, so web-canary gets
# (ready web-canary endpoints) / (all ready endpoints).
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero until every check passes:
#   1  Service web is missing, or its selector has a track key (one version only)
#   2  Service web has no ready web-canary endpoint
#   3  kube-proxy on some node has not written one branch per ready endpoint
#   4  the ready endpoints give web-canary another share than the one you want
set -uo pipefail
usage="usage: check.sh <percent> [namespace]   (e.g. check.sh 10)"
pct=${1:-}
if ! [[ "$pct" =~ ^[0-9]+$ ]] || (( pct < 1 || pct > 99 )); then
    echo "$usage" >&2
    exit 9
fi
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

# 1. Service web selects pods of both versions: no track key in its selector.
if ! sel=$(k get service web -o jsonpath='{.spec.selector}' 2>/dev/null); then
    echo "NOT YET  there is no Service web"
    echo "hint     kubectl apply -f manifests/service.yaml"
    exit 1
fi
track=$(k get service web -o jsonpath='{.spec.selector.track}')
if [[ -n "$track" ]]; then
    echo "NOT YET  Service web selects $sel: only track=$track pods match"
    echo "hint     kubectl patch service web --type=json" \
         "-p '[{\"op\":\"remove\",\"path\":\"/spec/selector/track\"}]'"
    exit 1
fi
echo "OK       Service web selects $sel: pods of both versions match"

# 2. Ready endpoints per Deployment (pod name prefix). Pods that start or stop
# flip their endpoint a moment later, so wait until the number of ready
# endpoints equals the replicas both Deployments ask for and stays the same on
# 3 polls in a row (up to about 30 seconds). Terminating pods have ready=false.
ready_eps() {
    k get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' \
        2>/dev/null | grep ' true$'
}
want=0; total=0; canary=0; last=""; same=0
for _ in $(seq 30); do
    want=$(k get deployments -l app=web -o jsonpath='{range .items[*]}{.spec.replicas}{"\n"}{end}' \
        2>/dev/null | awk '{s += $1} END {print s + 0}')
    eps=$(ready_eps)
    total=$(grep -c . <<<"$eps")
    canary=$(grep -c '^web-canary-' <<<"$eps")
    now="$want $total $canary"
    if (( total == want )) && [[ "$now" == "$last" ]]; then
        same=$((same + 1))
        (( same >= 2 )) && break
    else
        same=0
    fi
    last=$now
    sleep 1
done
stable=$((total - canary))
if (( canary == 0 )); then
    echo "NOT YET  Service web has $total ready endpoints, none of them web-canary"
    echo "hint     kubectl get pods -l track=canary, then kubectl describe pod <name>"
    exit 2
fi
echo "OK       $total ready endpoints: $stable web-stable, $canary web-canary"

# 3. kube-proxy on every node writes one branch per ready endpoint in the
# KUBE-SVC chain of the Service, a moment after the EndpointSlice changes: retry.
svc_ns=$(k get service web -o jsonpath='{.metadata.namespace}')
pods=$(kubectl get pods -n kube-system -l k8s-app=kube-proxy -o name 2>/dev/null)
nodes=$(grep -c . <<<"$pods")
behind=""
for _ in $(seq 15); do
    behind=""
    for p in $pods; do
        n=$(kubectl exec -n kube-system "$p" -c kube-proxy -- iptables-save -t nat 2>/dev/null \
            | grep -cE -- "^-A KUBE-SVC-.*\"$svc_ns/web -> .* -j KUBE-SEP-")
        (( n == total )) || behind="$behind ${p#pod/}=$n"
    done
    [[ -z "$behind" && $nodes -gt 0 ]] && break
    sleep 1
done
fail=0
if [[ -n "$behind" || $nodes -eq 0 ]]; then
    echo "NOT YET  kube-proxy branches for Service web, expected $total:${behind:- no kube-proxy pod}"
    echo "hint     kube-proxy rewrites its rules a moment later: run the script again"
    fail=3
else
    echo "OK       kube-proxy on $nodes nodes wrote $total branches, one per ready endpoint"
fi

# 4. Every branch gets 1/N of new connections, so web-canary gets canary/total.
share=$(awk -v c="$canary" -v t="$total" 'BEGIN {printf "%.4g", 100 * c / t}')
if (( canary * 100 == pct * total )); then
    echo "OK       web-canary has $canary of $total ready endpoints: $share% of new connections"
else
    echo "NOT YET  web-canary has $canary of $total ready endpoints:" \
         "$share% of new connections, not $pct%"
    if (( canary * (100 - pct) % pct == 0 )); then
        echo "hint     $pct% needs $(( canary * (100 - pct) / pct )) ready web-stable" \
             "endpoints for $canary web-canary; now $stable"
    else
        echo "hint     $pct% is no whole number of endpoints with $canary web-canary:" \
             "kubectl get deployments -l app=web"
    fi
    (( fail )) || fail=4
fi
exit "$fail"
