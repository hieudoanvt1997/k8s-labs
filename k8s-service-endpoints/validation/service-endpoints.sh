#!/usr/bin/env bash
# Four checks for the k8s-service-endpoints lesson.
#
#   0  all four checks pass
#   1  the deployment does not reach 3 Ready replicas
#   2  the EndpointSlice does not match the pod IPs: the lesson lost what it teaches
#   3  service/web not found, or it has no ClusterIP
#   9  tooling error
#
# Usage: service-endpoints.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  ERROR missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  ERROR %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

kubectl -n "$NS" get svc/web >/dev/null 2>&1 \
  || bad "service/web not found in namespace $NS" 3
ok "service/web exists"

deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "3" ]] && break
    sleep 2
done
[[ "$ready" == "3" ]] || bad "only $ready/3 pods Ready after ${WAIT}s" 1
ok "status.readyReplicas = 3"

# The Service must have a real ClusterIP. "None" means headless: this lesson does
# not cover that type, and every claim about a stable address would be wrong.
cip=$(kubectl -n "$NS" get svc/web -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
[[ -n "$cip" && "$cip" != "None" ]] || bad "service/web has no ClusterIP (='$cip')" 3
ok "service/web has ClusterIP $cip"

# The key check: the set of IPs in the EndpointSlice must EQUAL the set of pod IPs.
#
# Compare sets, not counts. Three addresses with the wrong IPs would still pass a
# count, while the thing the lesson proves (the list is kept right automatically)
# would be false.
deadline=$((SECONDS + WAIT))
while (( SECONDS < deadline )); do
    pod_ips=$(kubectl -n "$NS" get pods -l app=web \
                -o jsonpath='{.items[*].status.podIP}' 2>/dev/null | tr ' ' '\n' | sort -u)
    ep_ips=$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
               -o jsonpath='{.items[*].endpoints[*].addresses[*]}' 2>/dev/null | tr ' ' '\n' | sort -u)
    [[ -n "$pod_ips" && "$pod_ips" == "$ep_ips" ]] && break
    sleep 2
done
if [[ -z "$pod_ips" || "$pod_ips" != "$ep_ips" ]]; then
    printf '  pod  : %s\n' "$(tr '\n' ' ' <<<"$pod_ips")" >&2
    printf '  slice: %s\n' "$(tr '\n' ' ' <<<"$ep_ips")" >&2
    bad "EndpointSlice does not match the pod IPs" 2
fi
ok "EndpointSlice matches all $(wc -l <<<"$pod_ips" | tr -d ' ') pod IPs"

printf 'checks=%d\n' "$checks"
exit 0
