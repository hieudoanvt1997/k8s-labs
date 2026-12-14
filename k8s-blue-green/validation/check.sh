#!/usr/bin/env bash
# Self-check for the blue-green lab: is Service web on the version you expect?
#
#   validation/check.sh blue      # before the switch, or after switching back
#   validation/check.sh green     # after switching to green
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <blue|green> [namespace]}
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

sel=$(k get service web -o jsonpath='{.spec.selector.version}' 2>/dev/null)
if [[ "$sel" != "$want" ]]; then
    echo "NOT YET  Service web selects version=${sel:-<none>}, expected $want"
    echo "hint     kubectl patch service web -p '{\"spec\":{\"selector\":{\"version\":\"$want\"}}}'"
    exit 1
fi
echo "OK       Service web selects version=$want"

eps=$(k get endpointslices -l kubernetes.io/service-name=web \
      -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}')
total=$(grep -c . <<<"$eps")
match=$(grep -c "^web-$want-.* true$" <<<"$eps")
if (( total != 2 || match != 2 )); then
    echo "NOT YET  EndpointSlice has $match of $total endpoints as ready web-$want pods"
    echo "hint     wait a few seconds, then: kubectl get pods -l version=$want"
    exit 2
fi
echo "OK       EndpointSlice lists 2 ready web-$want pods"

# kube-proxy writes its rules a moment after the EndpointSlice changes: retry.
body=""
for _ in $(seq 10); do
    body=$(k exec client -- curl -s -m 2 http://web 2>/dev/null)
    [[ "$body" == "version=$want "* ]] && break
    sleep 1
done
if [[ "$body" != "version=$want "* ]]; then
    echo "NOT YET  a new connection got '${body:-nothing}'"
    exit 3
fi
echo "OK       a new connection is answered by: $body"
