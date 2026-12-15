#!/usr/bin/env bash
# Validation for the k8s-rbac-get-list lesson.
#
#   0  every check passes
#   1  user dev cannot get pod web (the Role lacks verb get)
#   2  user dev cannot list pods (the Role lacks verb list)
#   3  user qa has the wrong scope: lists every pod (the Role lacks resourceNames),
#      or cannot read pod web even when filtering by metadata.name
#   9  tool error
#
# Every check asks the API server through impersonation (--as): the RBAC
# authorizer answers exactly as when that user sends the request.
#
# Usage: rbac-get-list.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# `auth can-i` exits 0 on yes, 1 on no; any other code is a tool error.
can() {
    local out rc
    out=$(kubectl -n "$NS" auth can-i "$@" 2>&1); rc=$?
    if (( rc > 1 )); then bad "auth can-i $* failed: $out" 9; fi
    return "$rc"
}

# The RBAC authorizer reads Role/RoleBinding through an informer: right after
# an apply it can lag a moment. "Must be allowed" checks retry until the wait
# limit; "must be denied" checks run after the allowed ones, when the cache
# already holds the Role.
WAIT=${2:-20}; (( WAIT > 20 )) && WAIT=20
eventually() {
    local deadline=$((SECONDS + WAIT))
    while :; do
        "$@" && return 0
        (( SECONDS >= deadline )) && return 1
        sleep 1
    done
}
qa_web() {
    kubectl -n "$NS" get pods --as=qa --field-selector metadata.name=web -o name >/dev/null 2>&1
}

eventually can get pods/web --as=dev || bad "dev cannot get pods/web" 1
ok "dev can get pods/web"

eventually can list pods --as=dev || bad "dev cannot list pods" 2
ok "dev can list pods"

eventually qa_web || bad "qa cannot list pod web even with --field-selector metadata.name=web" 3
ok "qa lists pod web with --field-selector metadata.name=web"

if can list pods --as=qa; then
    bad "qa can list every pod: the Role of qa does not limit resourceNames" 3
fi
ok "qa cannot list pods without filtering by name"

printf 'checks=%d\n' "$checks"
exit 0
