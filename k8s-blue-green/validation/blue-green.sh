#!/usr/bin/env bash
# Grader for the k8s-blue-green lab, at the end state of the lab: Service web
# has switched to green, Deployment web-blue has been deleted.
#
#   0  all checks pass
#   1  Deployment web-green does not have 2 Ready pods (switching the selector
#      to a version that is not ready)
#   2  the EndpointSlice of Service web has no endpoints (the selector matches
#      no pod, e.g. a typo in the version value)
#   3  the EndpointSlice has endpoints that are not web-green pods (the selector
#      still picks blue, or only app=web so both versions are mixed)
#   4  pod client calls http://web and does not get an answer from green
#   9  tooling error
#
# Usage: blue-green.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - the green version must be ready before anything is said about switching to it.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(k get deploy/web-green -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    (( ready >= 2 )) && break
    sleep 2
done
(( ready >= 2 )) || bad "web-green has only $ready/2 Ready pods after ${WAIT}s" 1
ok "web-green has $ready Ready pods"

# 2 + 3 - read the endpoints of Service web. Wait for exactly 2 endpoints, both
# web-green pods with ready=true, then classify: empty (selector matches nothing)
# is different from foreign endpoints (selector still picks blue, or mixes both).
deadline=$((SECONDS + WAIT)); total=0; green=0; other=0
while (( SECONDS < deadline )); do
    eps=$(k get endpointslices -l kubernetes.io/service-name=web \
            -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' 2>/dev/null)
    total=$(grep -c . <<<"$eps")
    green=$(grep -c '^web-green-.* true$' <<<"$eps")
    other=$(grep -vc '^web-green-' <<<"$eps")
    [[ -z "$eps" ]] && other=0
    (( total == 2 && green == 2 )) && break
    sleep 2
done
(( total > 0 )) || bad "the EndpointSlice of web has no endpoints: the selector matches no pod" 2
ok "the EndpointSlice of web has $total endpoints"
(( other == 0 && green == 2 )) || bad "the EndpointSlice of web has $other endpoints that are not web-green (green ready: $green)" 3
ok "all $green endpoints are web-green pods, ready=true"

# 4 - traffic through the Service really reaches green.
deadline=$((SECONDS + WAIT)); cready=""
while (( SECONDS < deadline )); do
    cready=$(k get pod client -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$cready" == "True" ]] && break
    sleep 2
done
[[ "$cready" == "True" ]] || bad "pod client is not Ready (Ready=${cready:-none})" 9

body=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    body=$(k exec client -- curl -s -m 3 http://web 2>/dev/null)
    [[ "$body" == version=green* ]] && break
    sleep 2
done
[[ "$body" == version=green* ]] || bad "client called http://web and got '${body:-nothing}', not green" 4
ok "client called http://web and got '$body'"

printf 'checks=%d\n' "$checks"
exit 0
