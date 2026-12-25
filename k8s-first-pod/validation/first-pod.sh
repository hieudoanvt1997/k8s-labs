#!/usr/bin/env bash
# Grader for the k8s-first-pod lesson, in the end state of the lesson: the
# first pod `web` was deleted and nothing brought it back, so the reader
# created it again from manifests/web.yaml and sent three requests to nginx
# from inside the container. The log of the new pod holds those requests.
#
#   0  all checks pass
#   1  pod web is missing
#   2  pod web is not Ready
#   3  the log of pod web has fewer than 3 requests
#   9  tool error
#
# Usage: first-pod.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: pod web exists.
k get pod web -o name >/dev/null 2>&1 || bad "pod web not found in namespace $NS" 1
ok "pod web exists in namespace $NS"

# 2: its container runs.
k wait pod/web --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
    || bad "pod web is not Ready after ${WAIT}s" 2
ok "pod web is Ready"

# 3: nginx logged at least three requests (access log goes to stdout).
count=$(k logs web 2>/dev/null | grep -c '"GET / HTTP/1.1" 200')
[[ "$count" -ge 3 ]] || bad "the log of pod web has $count request(s), expected at least 3" 3
ok "the log of pod web has $count requests"

printf 'checks=%d\n' "$checks"
exit 0
