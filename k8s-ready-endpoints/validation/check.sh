#!/usr/bin/env bash
# Self-check for the ready-endpoints lab: does Service web send traffic to
# every web pod? Run it in the lab namespace.
#
#   validation/check.sh serving     # goal: every web pod ready, client gets 200
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero until every check passes:
#   1  fewer than 3 web pods are Running
#   2  some endpoint of Service web is not ready (or there is none)
#   3  client does not get HTTP 200 through Service web
set -uo pipefail
want=${1:?usage: check.sh serving [namespace]}
if [[ "$want" != serving ]]; then
    echo "usage: check.sh serving [namespace]" >&2
    exit 9
fi
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

# 1. The containers started: web pods in phase Running.
running=$(k get pods -l app=web --field-selector=status.phase=Running -o name | grep -c .)
if (( running < 3 )); then
    echo "NOT YET  $running of 3 web pods are Running"
    echo "hint     kubectl get pods -l app=web, then kubectl describe pod <name>"
    exit 1
fi
echo "OK       $running web pods are Running"

# 2. Every endpoint of Service web is ready. The EndpointSlice changes a moment
# after a pod's Ready condition does: retry for about 10 seconds.
eps=""; total=0; nready=0
for _ in $(seq 10); do
    eps=$(k get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}')
    total=$(grep -c . <<<"$eps")
    nready=$(grep -c ' true$' <<<"$eps")
    (( total > 0 && nready == total )) && break
    sleep 1
done
fail=0
if (( total == 0 )); then
    echo "NOT YET  Service web has no endpoints"
    echo "hint     its selector matches no pod: kubectl get pods -l app=web --show-labels"
    fail=2
elif (( nready < total )); then
    notready=$(awk '$2 != "true" {print $1}' <<<"$eps")
    echo "NOT YET  $nready of $total endpoints are ready; not ready: $(paste -sd' ' <<<"$notready")"
    echo "hint     kubectl get events --field-selector" \
         "involvedObject.name=$(head -n1 <<<"$notready"),reason=Unhealthy"
    fail=2
else
    echo "OK       all $total endpoints of Service web are ready"
fi

# 3. A new connection through the Service gets HTTP 200. kube-proxy rewrites
# its rules a moment after the EndpointSlice changes: retry when endpoints
# are ready, try once when they are not.
tries=1; (( fail == 0 )) && tries=10
code=""
for _ in $(seq "$tries"); do
    code=$(k exec client -- curl -s -m 3 -o /dev/null -w '%{http_code}' http://web 2>/dev/null)
    [[ "$code" == 200 ]] && break
    sleep 1
done
if [[ "$code" == 200 ]]; then
    echo "OK       client gets HTTP 200 from http://web"
else
    echo "NOT YET  client gets HTTP ${code:-nothing} from http://web"
    if (( fail )); then
        echo "hint     Service web only sends traffic to ready endpoints: fix the check above"
    else
        echo "hint     kube-proxy may not have updated its rules yet: run the script again"
    fi
    (( fail )) || fail=3
fi

exit "$fail"
