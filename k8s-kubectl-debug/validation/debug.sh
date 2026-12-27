#!/usr/bin/env bash
# Grader for the k8s-kubectl-debug lesson. It checks pod api, the pod the
# reader debugs in the exercise, and tells apart how far the debugging got.
#
#   0  api is Ready and has a running ephemeral container that sees the
#      /whoami process of container server and reads its files
#   1  pod api is not Ready                      -> negative/api-not-ready.yaml
#   2  api has no running ephemeral container    -> negative/api-no-debugger.yaml
#   3  ephemeral containers run, but none sees the process of server
#   4  one sees it, but cannot read the files of server
#   9  tool error, or pod api does not exist
#
# Usage: debug.sh <namespace> [wait_seconds]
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
kubectl -n "$NS" wait pod/api --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "pod api does not exist" 9

kubectl -n "$NS" wait pod/api --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "pod api is not Ready after ${WAIT}s" 1
ok "pod api is Ready"

# Ephemeral containers that are running now (a stopped one never restarts).
jp='{range .status.ephemeralContainerStatuses[*]}{.name}{" "}{.state.running.startedAt}{"\n"}{end}'
running=$(kubectl -n "$NS" get pod api -o jsonpath="$jp" | awk 'NF == 2 {print $1}')
[[ -n $running ]] || bad "pod api has no running ephemeral container" 2
ok "pod api has a running ephemeral container"

seen=""
for c in $running; do
    pid=$(kubectl -n "$NS" exec api -c "$c" -- ps -o pid,args 2>/dev/null |
        awk '$2 == "/whoami" {print $1; exit}')
    [[ -n $pid ]] || continue
    seen=$c
    if kubectl -n "$NS" exec api -c "$c" -- ls "/proc/$pid/root/etc/api/settings.yaml" \
        >/dev/null 2>&1; then
        ok "ephemeral container $c sees the /whoami process of server"
        ok "ephemeral container $c reads the files of server"
        echo "checks=$checks"
        exit 0
    fi
done
[[ -n $seen ]] && bad "ephemeral container $seen sees server but cannot read its files" 4
bad "no ephemeral container in api sees the process of server" 3
