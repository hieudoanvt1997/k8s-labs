#!/usr/bin/env bash
# Validation for the k8s-canary lesson, in the end state of the lab: web-stable
# 9 pods, web-canary 1 pod, Service web selects app=web, the canary gets 1/10 of
# new connections.
#
#   0  every check passes
#   1  Service web is missing, or its selector has a track key (selects one
#      version only, the canary gets 0% or 100%)
#   2  no web-canary endpoint has ready=true (canary pod not Ready or not
#      matching the selector)
#   3  ready canary endpoints times 10 differs from all ready endpoints: the
#      canary no longer gets 1/10 of new connections
#   4  kube-proxy has not written exactly one branch per ready endpoint
#   9  tooling error
#
# Usage: canary.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# Ready=true endpoints of Service web, one "<pod> true" line each.
ready_eps() {
    k get endpointslices -l kubernetes.io/service-name=web \
        -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' 2>/dev/null \
        | grep ' true$'
}

# 1 - the Service must select both versions: only the shared label.
sel=$(k get service web -o jsonpath='{.spec.selector}' 2>/dev/null) \
    || bad "there is no Service web" 1
track=$(k get service web -o jsonpath='{.spec.selector.track}' 2>/dev/null)
[[ -z "$track" ]] || bad "selector of Service web has track=$track ($sel): selects one version only" 1
ok "selector of Service web: $sel"

# 2 - the canary must have at least one ready endpoint.
deadline=$((SECONDS + WAIT)); canary=0
while (( SECONDS < deadline )); do
    canary=$(ready_eps | grep -c '^web-canary-')
    (( canary >= 1 )) && break
    sleep 2
done
(( canary >= 1 )) || bad "no web-canary endpoint has ready=true after ${WAIT}s" 2
ok "web-canary has $canary ready endpoint(s)"

# 3 - the share. Wait until the number of ready endpoints equals the replicas
# both Deployments ask for (rollout done, extra pods gone from the slice), then
# compare.
want=0; total=0
deadline=$((SECONDS + WAIT))
while (( SECONDS < deadline )); do
    want=$(k get deployments -l app=web -o jsonpath='{range .items[*]}{.spec.replicas}{"\n"}{end}' 2>/dev/null \
            | awk '{s+=$1} END {print s+0}')
    eps=$(ready_eps)
    total=$(grep -c . <<<"$eps")
    canary=$(grep -c '^web-canary-' <<<"$eps")
    (( want > 0 && total == want )) && break
    sleep 2
done
(( canary * 10 == total )) \
    || bad "canary has $canary/$total ready endpoints: it gets 1/$(( total / (canary > 0 ? canary : 1) )), not 1/10" 3
ok "canary has $canary/$total ready endpoints (1/10)"

# 4 - kube-proxy: one branch per ready endpoint in the KUBE-SVC chain of the Service.
kubectl -n kube-system rollout status ds/kube-proxy --timeout=60s >/dev/null 2>&1 \
    || bad "kube-proxy is not ready" 9
deadline=$((SECONDS + WAIT)); rules=0
while (( SECONDS < deadline )); do
    rules=$(kubectl exec -n kube-system ds/kube-proxy -- iptables-save -t nat 2>/dev/null \
            | grep -cE -- "^-A KUBE-SVC-.*\"$NS/web -> .* -j KUBE-SEP-")
    (( rules == total )) && break
    sleep 2
done
(( rules == total )) || bad "KUBE-SVC chain of web has $rules branches, the EndpointSlice has $total ready endpoints" 4
ok "kube-proxy wrote $rules branches for $total ready endpoints"

printf 'checks=%d\n' "$checks"
exit 0
