#!/usr/bin/env bash
# Grader for the k8s-clusterrole-binding lesson. Every check asks the API
# server through kubectl auth can-i with --as: the RBAC authorizer answers as
# if that user sent the request.
#
#   0  every check passes
#   1  user oncall cannot list nodes (cluster scope)
#   2  user oncall cannot list pods in all namespaces
#   3  user dev cannot delete pods in the namespace  -> negative/view-binding.yaml
#   4  user dev can delete pods in namespace default: the grant is wider than
#      the namespace                                  -> negative/cluster-binding.yaml
#   5  user dev cannot list pods in namespace team-b
#   6  user dev can delete pods in namespace team-b
#   9  tool error
#
# Usage: rbac-scope.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-20}; (( WAIT > 20 )) && WAIT=20
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# can <user> <can-i arguments>: exit 0 on yes, 1 on no, anything else is a
# tool error.
can() {
    local out rc
    out=$(kubectl auth can-i "${@:2}" --as="$1" 2>&1); rc=$?
    if (( rc > 1 )); then bad "auth can-i $* failed: $out" 9; fi
    return "$rc"
}

# Bindings reach the authorizer through a cache: "must be allowed" checks are
# asked again until the wait limit. "Must be denied" checks run after them.
eventually() {
    local deadline=$((SECONDS + WAIT))
    while :; do
        can "$@" && return 0
        (( SECONDS >= deadline )) && return 1
        sleep 1
    done
}

eventually oncall list nodes -A || bad "oncall cannot list nodes at cluster scope" 1
ok "oncall can list nodes"
eventually oncall list pods -A || bad "oncall cannot list pods in all namespaces" 2
ok "oncall can list pods in all namespaces"

eventually dev delete pods -n "$NS" || bad "dev cannot delete pods in namespace $NS" 3
ok "dev can delete pods in namespace $NS"
if can dev delete pods -n default; then
    bad "dev can delete pods in namespace default: the grant is wider than $NS" 4
fi
ok "dev cannot delete pods in namespace default"

eventually dev list pods -n team-b || bad "dev cannot list pods in namespace team-b" 5
ok "dev can list pods in namespace team-b"
if can dev delete pods -n team-b; then
    bad "dev can delete pods in namespace team-b" 6
fi
ok "dev cannot delete pods in namespace team-b"

echo "checks=$checks"
exit 0
