#!/usr/bin/env bash
# Checks for the k8s-secret-base64 lesson.
#
#   0  every check passes
#   1  Secret db-pass is missing, or data.password does not decode from base64 to s3cr3t-db
#   2  user dev reads the Secret straight from the API (get or list secrets)
#   3  user dev cannot create pods or cannot read pod logs,
#      so the lesson can no longer build the path that reads the Secret through a pod
#   9  tool error
#
# Permission checks ask the API server with impersonation (--as): the RBAC
# authorizer answers exactly as it would for a request sent by dev.
#
# Usage: secret-base64.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
command -v base64 >/dev/null || bad "base64 not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# `auth can-i` exits 0 for yes, 1 for no; any other code is a tool error.
can() {
    local out rc
    out=$(kubectl -n "$NS" auth can-i "$@" 2>&1); rc=$?
    if (( rc > 1 )); then bad "auth can-i $* failed: $out" 9; fi
    return "$rc"
}

# The RBAC authorizer reads Role/RoleBinding through an informer: right after an
# apply it may lag one beat. Checks that must be allowed retry until the wait
# limit; checks that must be denied run afterwards, once the cache holds the Role
# (the same Role as the earlier checks).
WAIT=${2:-20}; (( WAIT > 20 )) && WAIT=20
eventually() {
    local deadline=$((SECONDS + WAIT))
    while :; do
        "$@" && return 0
        (( SECONDS >= deadline )) && return 1
        sleep 1
    done
}

b64=$(kubectl -n "$NS" get secret db-pass -o jsonpath='{.data.password}' 2>/dev/null) \
    || bad "cannot read Secret db-pass" 1
[[ -n "$b64" ]] || bad "Secret db-pass has no key password" 1
val=$(printf '%s' "$b64" | base64 -d 2>/dev/null) || bad "data.password is not valid base64" 1
[[ "$val" == "s3cr3t-db" ]] || bad "data.password decodes to '$val', not s3cr3t-db" 1
ok "data.password of db-pass decodes from base64 to s3cr3t-db, no key needed"

eventually can create pods --as=dev || bad "dev cannot create pods" 3
ok "dev can create pods"
eventually can get pods/log --as=dev || bad "dev cannot read pod logs" 3
ok "dev can read pod logs"

if can get secrets/db-pass --as=dev; then
    bad "dev can get Secret db-pass from the API: dev's Role has a rule on secrets" 2
fi
if can list secrets --as=dev; then
    bad "dev can list secrets from the API: dev's Role has a rule on secrets" 2
fi
ok "dev can neither get nor list secrets from the API"

printf 'checks=%d\n' "$checks"
exit 0
