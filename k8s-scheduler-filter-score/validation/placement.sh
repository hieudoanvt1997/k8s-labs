#!/usr/bin/env bash
# Grader for the k8s-scheduler-filter-score lesson. It checks the pods the
# reader must get placed, and tells apart which one the scheduler could not place.
#
#   0  pod batch runs on a node, and every pod of Deployment agent runs on a node
#   1  there is no pod batch                                -> negative/batch-missing.yaml
#   2  pod batch has no node: no node passed Filter         -> negative/batch-too-big.yaml
#   3  Deployment agent is missing, or one of its pods has
#      no node (port 9100 is taken on every worker)         -> negative/agent-port-taken.yaml
#   9  tool error
#
# Usage: placement.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# reason <pod>: the reason of the PodScheduled condition (Unschedulable when
# the scheduler tried and found no node), empty before the first attempt.
reason() { k get pod "$1" -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].reason}'; }

# 1: pod batch exists (right after apply; a few seconds of slack).
limit=$(( WAIT < 10 ? WAIT : 10 ))
found=""
for _ in $(seq 1 "$limit"); do
    if k get pod batch >/dev/null 2>&1; then found=1; break; fi
    sleep 1
done
[[ -n $found ]] || bad "there is no pod batch" 1
ok "pod batch exists"

# 2: batch is bound to a node and ready. Stop early once the scheduler has
# reported it unschedulable: it stays that way until the cluster changes.
node=""
for _ in $(seq 1 "$WAIT"); do
    node=$(k get pod batch -o jsonpath='{.spec.nodeName}')
    [[ -n $node ]] && break
    [[ $(reason batch) == Unschedulable ]] && break
    sleep 1
done
[[ -n $node ]] || bad "pod batch has no node: $(k get pod batch \
  -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].message}')" 2
k wait pod/batch --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "pod batch is on $node but not ready" 2
ok "pod batch runs on $node"

# 3: every pod of Deployment agent is bound to a node and ready.
k get deployment agent >/dev/null 2>&1 || bad "there is no Deployment agent" 3
for _ in $(seq 1 "$WAIT"); do
    want=$(k get deployment agent -o jsonpath='{.spec.replicas}')
    have=$(k get deployment agent -o jsonpath='{.status.availableReplicas}')
    [[ ${have:-0} -ge ${want:-1} ]] && break
    stuck=""
    for p in $(k get pods -l app=agent -o name); do
        [[ $(reason "${p#pod/}") == Unschedulable ]] && stuck=${p#pod/}
    done
    [[ -n $stuck ]] && bad "agent pod $stuck has no node" 3
    sleep 1
done
[[ ${have:-0} -ge ${want:-1} ]] || bad "Deployment agent has ${have:-0}/$want pods available" 3
ok "Deployment agent has $have/$want pods available"
echo "checks=$checks"
