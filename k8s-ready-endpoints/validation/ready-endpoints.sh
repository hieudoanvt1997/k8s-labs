#!/usr/bin/env bash
# Four checks for lesson k8s-ready-endpoints.
#
#   0  all four checks pass
#   1  fewer than 3 web pods in phase Running: the lesson needs the pods
#      RUNNING before it can talk about Running pods that get no traffic
#   2  the EndpointSlice of Service web has no endpoint: the selector matches
#      no pod; this is a DIFFERENT fault from the one the lesson teaches
#   3  endpoints exist but fewer than 3 are ready=true: the readiness probe is
#      broken, the fault the lesson teaches (at the end of the lesson the probe
#      must already be fixed)
#   4  enough ready endpoints but client still gets no HTTP 200 through the
#      Service: the fault is behind the EndpointSlice (e.g. wrong targetPort)
#   9  tool error or pod client missing
#
# Usage: ready-endpoints.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  ERROR missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  ERROR %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - web pods must be RUNNING. Read the phase, not Ready: this check separates
# "container did not start" from "container started but is not ready".
deadline=$((SECONDS + WAIT)); running=0
while (( SECONDS < deadline )); do
    running=$(kubectl -n "$NS" get pods -l app=web --field-selector=status.phase=Running \
                -o name 2>/dev/null | wc -l | tr -d ' ')
    (( running >= 3 )) && break
    sleep 2
done
(( running >= 3 )) || bad "only $running/3 web pods in phase Running after ${WAIT}s" 1
ok "$running web pods in phase Running"

# 2 + 3 - read the ready condition of every endpoint in the EndpointSlice. Wait
# until 3 endpoints are ready=true or time runs out, then classify: completely
# empty (selector) is different from present but not ready (readiness).
deadline=$((SECONDS + WAIT)); total=0; nready=0
while (( SECONDS < deadline )); do
    conds=$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
              -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' 2>/dev/null)
    total=$(grep -c . <<<"$conds")
    nready=$(grep -cx true <<<"$conds")
    (( nready >= 3 )) && break
    sleep 2
done
(( total > 0 )) || bad "EndpointSlice of web has no endpoint: the selector matches no pod" 2
ok "EndpointSlice of web has $total endpoints"
(( nready >= 3 )) || bad "only $nready/$total endpoints ready=true after ${WAIT}s: readiness probe not passing" 3
ok "$nready endpoints ready=true"

# 4 - traffic through the Service really reaches a pod. Needs pod client Ready.
deadline=$((SECONDS + WAIT)); cready=""
while (( SECONDS < deadline )); do
    cready=$(kubectl -n "$NS" get pod client \
               -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$cready" == "True" ]] && break
    sleep 2
done
[[ "$cready" == "True" ]] || bad "pod client is not Ready (Ready=${cready:-none})" 9

code=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    code=$(kubectl -n "$NS" exec client -- curl -s -m 3 -o /dev/null -w '%{http_code}' http://web 2>/dev/null)
    [[ "$code" == "200" ]] && break
    sleep 2
done
[[ "$code" == "200" ]] || bad "client calling http://web got '${code:-nothing}', not 200" 4
ok "client calling http://web got 200"

printf 'checks=%d\n' "$checks"
exit 0
