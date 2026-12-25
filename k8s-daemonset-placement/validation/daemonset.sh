#!/usr/bin/env bash
# Grader for the k8s-daemonset-placement lesson, in the end state of the
# lesson: the reader added a toleration for the control plane taint, so the
# DaemonSet controller wants a node-agent pod on every node, and every one of
# those pods is up to date and ready.
#
#   0  all checks pass
#   1  DaemonSet node-agent is missing
#   2  node-agent does not want a pod on every node (a taint is not tolerated)
#   3  the pods of node-agent are not all up to date and ready within the wait
#   9  tool error
#
# Usage: daemonset.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: the DaemonSet exists.
k get daemonset node-agent -o name >/dev/null 2>&1 || bad "DaemonSet node-agent not found in namespace $NS" 1
ok "DaemonSet node-agent exists in namespace $NS"

# 2: once the controller has processed the current spec, it wants a pod on
# every node of the cluster.
gen=""; seen=""
for _ in $(seq "$WAIT"); do
    gen=$(k get daemonset node-agent -o jsonpath='{.metadata.generation}')
    seen=$(k get daemonset node-agent -o jsonpath='{.status.observedGeneration}')
    [[ -n "$seen" && "$seen" == "$gen" ]] && break
    sleep 1
done
[[ -n "$seen" && "$seen" == "$gen" ]] || bad "the DaemonSet controller has not processed node-agent after ${WAIT}s" 3
nodes=$(kubectl get nodes -o name | wc -l)
want=$(k get daemonset node-agent -o jsonpath='{.status.desiredNumberScheduled}')
[[ "${want:-0}" -eq "$nodes" ]] || bad "node-agent wants ${want:-0} pods for $nodes nodes" 2
ok "node-agent wants a pod on each of the $nodes nodes"

# 3: every wanted pod is up to date and ready.
updated=0; ready=0
for _ in $(seq "$WAIT"); do
    updated=$(k get daemonset node-agent -o jsonpath='{.status.updatedNumberScheduled}')
    ready=$(k get daemonset node-agent -o jsonpath='{.status.numberReady}')
    [[ "${updated:-0}" -eq "$want" && "${ready:-0}" -eq "$want" ]] && break
    sleep 1
done
[[ "${updated:-0}" -eq "$want" && "${ready:-0}" -eq "$want" ]] \
    || bad "node-agent has ${ready:-0} ready and ${updated:-0} up-to-date pods of $want after ${WAIT}s" 3
ok "all $want pods of node-agent are up to date and ready"

printf 'checks=%d\n' "$checks"
exit 0
