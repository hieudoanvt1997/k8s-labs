#!/usr/bin/env bash
# Five checks for the k8s-networkpolicy-basics lesson. Every check is a real
# connection from one of the caller pods to Service api.
#
#   0  all checks pass
#   1  batch reaches api on port 80 or 8080: api is not isolated, or some
#      policy lets everyone in                     -> negative/allow-all.yaml
#   2  frontend does not reach api on port 80      -> negative/wrong-port.yaml
#   3  monitor does not reach api on port 8080     -> negative/monitor-typo.yaml
#   4  monitor does not reach api on port 80 (the exercise)
#   5  frontend reaches api on port 8080: the rule for frontend is wider
#      than port 80
#   9  tool error, or a pod of the lesson is not Ready
#
# Usage: networkpolicy.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

for pod in frontend monitor batch; do
    kubectl -n "$NS" wait "pod/$pod" --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
      || bad "pod $pod is not Ready" 9
done
kubectl -n "$NS" wait pod -l app=api --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "the api pod is not Ready" 9

reaches() {
    kubectl -n "$NS" exec "$1" -- curl -s -m 2 -o /dev/null "http://api:$2" >/dev/null 2>&1
}
# The network plugin follows a new policy a few seconds late: wait up to
# 30 seconds for the expected answer before failing.
expect() {
    local deadline=$((SECONDS + 30))
    while (( SECONDS < deadline )); do
        if reaches "$2" "$3"; then [[ $1 == open ]] && return 0
        else [[ $1 == blocked ]] && return 0; fi
        sleep 1
    done
    return 1
}

expect blocked batch 80 || bad "batch reaches api on port 80" 1
expect blocked batch 8080 || bad "batch reaches api on port 8080" 1
ok "batch reaches api on no port"
expect open frontend 80 || bad "frontend does not reach api on port 80" 2
ok "frontend reaches api on port 80"
expect open monitor 8080 || bad "monitor does not reach api on port 8080" 3
ok "monitor reaches api on port 8080"
expect open monitor 80 || bad "monitor does not reach api on port 80" 4
ok "monitor reaches api on port 80"
expect blocked frontend 8080 || bad "frontend reaches api on port 8080" 5
ok "frontend does not reach api on port 8080"

printf 'checks=%d\n' "$checks"
exit 0
