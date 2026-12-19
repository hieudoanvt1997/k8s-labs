#!/usr/bin/env bash
# Four checks for the k8s-deployment-basics lesson.
#
# The exit code CLASSIFIES the failure, it does not only report one: the
# negative cases rely on it to prove that validation tells two different kinds
# of breakage apart:
#
#   0  all four checks pass
#   1  wrong declared replica count     -> negative/replicas-1.yaml
#   2  pods cannot run                  -> negative/bad-image.yaml
#   3  Deployment not found
#   9  tooling error (no kubectl, cluster unreachable)
#
# Usage: deployment-3-replicas.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  ERROR missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=3
checks=0

ok()   { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad()  { printf '  ERROR %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - the Deployment exists
kubectl -n "$NS" get deploy/nginx >/dev/null 2>&1 \
  || bad "deploy/nginx not found in namespace $NS" 3
ok "deploy/nginx exists"

# 2 - the declared replica count is exactly 3
spec=$(kubectl -n "$NS" get deploy/nginx -o jsonpath='{.spec.replicas}' 2>/dev/null)
[[ "$spec" == "$WANT" ]] \
  || bad "spec.replicas = ${spec:-<empty>}, this lesson teaches $WANT replicas" 1
ok "spec.replicas = $WANT"

# 3 - 3 pods Ready within the wait limit. nginx has no readinessProbe, so a
# container is Ready the moment it starts: require 3 polls in a row.
deadline=$((SECONDS + WAIT))
ready=0
streak=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/nginx -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    if [[ "$ready" == "$WANT" ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
(( streak >= 3 )) \
  || bad "only $ready/$WANT pods Ready after ${WAIT}s: the pods cannot run" 2
ok "status.readyReplicas = $WANT"

# 4 - every pod is Running; pods that are being deleted are ignored
phases=$(kubectl -n "$NS" get pods -l app=nginx \
         -o jsonpath='{range .items[*]}{.metadata.deletionTimestamp}/{.status.phase}{"\n"}{end}' \
         2>/dev/null | awk -F/ '$1 == "" {print $2}')
for p in $phases; do
    [[ "$p" == "Running" ]] || bad "a pod is in phase $p, not Running" 2
done
# Do NOT use `wc -w`: BSD wc pads with spaces ("       3"), GNU wc does not,
# so the string comparison passes on Linux CI and fails on macOS with the
# meaningless message "counted 3 pods, expected 3".
read -ra _pods <<<"$(echo $phases)"
n=${#_pods[@]}
[[ "$n" == "$WANT" ]] || bad "counted $n pods, expected $WANT" 2
ok "all $WANT pods are Running"

printf 'checks=%d\n' "$checks"
exit 0
