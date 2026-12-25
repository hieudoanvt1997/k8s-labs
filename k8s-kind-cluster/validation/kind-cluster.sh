#!/usr/bin/env bash
# Grader for the k8s-kind-cluster lesson, in the end state of the lesson:
# pod `web` was applied to cluster `lab` (not to the scratch cluster), was
# given a node of cluster `lab`, and is Ready.
#
#   0  all checks pass
#   1  pod web is missing from the namespace (it went to another cluster)
#   2  pod web is bound to a node that is not a node of cluster lab
#   3  pod web has a node of cluster lab but is not Ready
#   9  tool error
#
# Usage: kind-cluster.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: pod web exists in this namespace of this cluster.
k get pod web -o name >/dev/null 2>&1 || bad "pod web not found in namespace $NS" 1
ok "pod web exists in namespace $NS"

# 2: the node of pod web is a node of cluster lab. Read it as soon as the
# scheduler (or spec.nodeName) fills it in; do not wait for Ready first.
deadline=$((SECONDS + WAIT)); node=""
while (( SECONDS < deadline )); do
    node=$(k get pod web -o jsonpath='{.spec.nodeName}' 2>/dev/null)
    [[ -n "$node" ]] && break
    sleep 2
done
[[ -n "$node" ]] || bad "pod web has no node after ${WAIT}s" 2
kubectl get node "$node" -o name >/dev/null 2>&1 \
    || bad "pod web is bound to node $node, which is not a node of this cluster" 2
[[ "$node" == lab-* ]] || bad "pod web runs on node $node, not on a node of cluster lab" 2
ok "pod web runs on node $node of cluster lab"

# 3: the container started: pod web is Ready.
k wait pod/web --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
    || bad "pod web is not Ready after ${WAIT}s" 3
ok "pod web is Ready"

printf 'checks=%d\n' "$checks"
exit 0
