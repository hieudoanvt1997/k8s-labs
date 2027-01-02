#!/usr/bin/env bash
# Grader for the k8s-taints-tolerations lesson. It checks the two Deployments
# the reader must leave running on a cluster where lab-worker2 carries the
# label dedicated=batch and the taints dedicated=batch:NoSchedule/NoExecute.
#
#   0  every pod of Deployment web is available, and every pod of Deployment
#      etl runs on a node labelled dedicated=batch
#   1  there is no Deployment web, or its pods are not available
#                                                  -> negative/web-missing.yaml
#   2  Deployment etl is missing, or one of its pods has no node (no
#      toleration for the taint of the dedicated node)
#                                                  -> negative/etl-untolerated.yaml
#   3  a pod of etl runs on a node without the label dedicated=batch
#                                                  -> negative/etl-elsewhere.yaml
#   9  tool error
#
# Usage: dedicated.sh <namespace> [wait_seconds]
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

# rollout <deployment> <exit code>: wait until every pod of the Deployment is
# available; stop early once one of its pods is reported unschedulable.
rollout() {
    local d=$1 code=$2 want have stuck p
    for _ in $(seq 1 "$WAIT"); do
        want=$(k get deployment "$d" -o jsonpath='{.spec.replicas}')
        have=$(k get deployment "$d" -o jsonpath='{.status.availableReplicas}')
        [[ ${have:-0} -ge ${want:-1} ]] && break
        stuck=""
        for p in $(k get pods -l app="$d" -o name); do
            [[ $(reason "${p#pod/}") == Unschedulable ]] && stuck=${p#pod/}
        done
        [[ -n $stuck ]] && bad "$d pod $stuck has no node" "$code"
        sleep 1
    done
    [[ ${have:-0} -ge ${want:-1} ]] || bad "Deployment $d has ${have:-0}/$want pods available" "$code"
    ok "Deployment $d has $have/$want pods available"
}

# 1: Deployment web exists (right after apply; a few seconds of slack) and
# its pods are available.
limit=$(( WAIT < 10 ? WAIT : 10 ))
found=""
for _ in $(seq 1 "$limit"); do
    if k get deployment web >/dev/null 2>&1; then found=1; break; fi
    sleep 1
done
[[ -n $found ]] || bad "there is no Deployment web" 1
ok "Deployment web exists"
rollout web 1

# 2: Deployment etl exists and every pod of it is placed and available.
k get deployment etl >/dev/null 2>&1 || bad "there is no Deployment etl" 2
rollout etl 2

# 3: every pod of etl runs on a node labelled dedicated=batch.
for p in $(k get pods -l app=etl -o name); do
    node=$(k get "$p" -o jsonpath='{.spec.nodeName}')
    label=$(kubectl get node "$node" -o jsonpath='{.metadata.labels.dedicated}')
    [[ $label == batch ]] || bad "${p#pod/} runs on $node, which has no dedicated=batch" 3
done
ok "every etl pod runs on a node with dedicated=batch"
echo "checks=$checks"
