#!/usr/bin/env bash
# Lab helper: wait until kubelet has evicted one pod, then print what the pod
# object records about it.
#
# The phase of an evicted pod depends on how its containers exit: a container
# killed by a signal ends in Failed, but nginx exits 0 when it is stopped, so
# its pod can end in Succeeded, and status.reason may stay empty. The Evicted
# event written by kubelet is the same in every case, so this script waits for
# that event, not for a phase.
#
# Usage: wait-evicted.sh <pod> [timeout-seconds]
set -uo pipefail
pod=${1:?usage: wait-evicted.sh <pod> [timeout-seconds]}
timeout=${2:-180}

deadline=$((SECONDS + timeout)); n=0
while (( SECONDS < deadline )); do
    n=$(kubectl get events --field-selector "involvedObject.name=$pod,reason=Evicted" \
        -o name 2>/dev/null | wc -l)
    (( n > 0 )) && break
    sleep 1
done
if (( n == 0 )); then
    echo "no Evicted event for pod $pod after ${timeout}s" >&2
    exit 1
fi
# The pod object is updated a moment after the event.
for _ in $(seq 20); do
    [[ "$(kubectl get pod "$pod" -o jsonpath='{.status.phase}')" != Running ]] && break
    sleep 1
done
kubectl get pod "$pod" -o jsonpath='{"pod "}{.metadata.name}{": phase "}{.status.phase}{", reason "}{.status.reason}{"\n"}{range .status.conditions[?(@.type=="DisruptionTarget")]}{"condition DisruptionTarget: "}{.status}{", reason "}{.reason}{"\n"}{end}'
