#!/usr/bin/env bash
# Grader for the k8s-pod-troubleshooting lesson. It checks pod memory-hog,
# the pod the reader fixes, and tells apart the stage at which it fails.
#
#   0  memory-hog is scheduled, pulled, Ready, and stays up with 0 restarts
#   1  memory-hog has no node (scheduler)          -> negative/hog-pending.yaml
#   2  the kubelet cannot pull its image           -> negative/hog-bad-image.yaml
#   3  its container was OOMKilled                 -> negative/hog-low-limit.yaml
#   4  it has a node and an image but never becomes Ready, or restarts
#   9  tool error, or the pod does not exist
#
# Usage: troubleshooting.sh <namespace> [wait_seconds]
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
kubectl -n "$NS" wait pod/memory-hog --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "pod memory-hog does not exist" 9

jp() { kubectl -n "$NS" get pod memory-hog -o jsonpath="$1"; }

deadline=$((SECONDS + WAIT))
while :; do
    node=$(jp '{.spec.nodeName}')
    waiting=$(jp '{.status.containerStatuses[0].state.waiting.reason}')
    stopped="$(jp '{.status.containerStatuses[0].lastState.terminated.reason}')"
    stopped+=" $(jp '{.status.containerStatuses[0].state.terminated.reason}')"
    ready=$(jp '{.status.conditions[?(@.type=="Ready")].status}')

    if [[ -z $node ]] && kubectl -n "$NS" get events -o name \
        --field-selector involvedObject.name=memory-hog,reason=FailedScheduling | grep -q .; then
        bad "memory-hog has no node: the scheduler reports FailedScheduling" 1
    fi
    case $waiting in
        ErrImagePull|ImagePullBackOff|InvalidImageName)
            bad "the kubelet cannot pull the image of memory-hog ($waiting)" 2 ;;
    esac
    [[ $stopped == *OOMKilled* ]] && bad "memory-hog was OOMKilled" 3
    [[ $ready == True ]] && break
    if (( SECONDS >= deadline )); then
        [[ -z $node ]] && bad "memory-hog has no node after ${WAIT}s" 1
        bad "memory-hog is not Ready after ${WAIT}s" 4
    fi
    sleep 2
done
ok "memory-hog is scheduled on $node"
ok "the kubelet pulled the image and the container is Ready"

# Ready once is not enough: an app over its limit can pass the probe and be
# killed a moment later. Watch it for a few more seconds.
sleep 6
stopped="$(jp '{.status.containerStatuses[0].lastState.terminated.reason}')"
[[ $stopped == OOMKilled ]] && bad "memory-hog was OOMKilled after it became Ready" 3
restarts=$(jp '{.status.containerStatuses[0].restartCount}')
[[ $restarts == 0 ]] || bad "memory-hog restarted $restarts times" 4
ok "memory-hog stays up with 0 restarts"

echo "checks=$checks"
