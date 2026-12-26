#!/usr/bin/env bash
# Grader for the k8s-sidecar lesson, in the end state of the lesson: the Job
# report-sidecar runs proxy as a sidecar and has completed, and the reader
# turned log-shipper of the Job backup into a sidecar so backup completed too.
# The Job report-plain stays Running on purpose and is not graded.
#
#   0  all checks pass
#   1  Job report-sidecar or backup is missing
#   2  the pod template of a Job has no sidecar (no init container with
#      restartPolicy: Always)
#   3  a Job has not completed within the wait (or has failed)
#   4  app in report-sidecar did not reach proxy on its first try: it ran
#      before proxy listened
#   9  tool error
#
# Usage: sidecar.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

for job in report-sidecar backup; do
    # 1: the Job exists.
    k get job "$job" -o name >/dev/null 2>&1 || bad "Job $job not found in namespace $NS" 1
    ok "Job $job exists in namespace $NS"

    # 2: its pod template declares a sidecar.
    policies=$(k get job "$job" -o jsonpath='{.spec.template.spec.initContainers[*].restartPolicy}')
    [[ " $policies " == *" Always "* ]] \
        || bad "Job $job has no init container with restartPolicy: Always" 2
    ok "Job $job declares a sidecar"
done

for job in report-sidecar backup; do
    # 3: the Job completes; a Failed condition ends the wait early.
    state=""
    for _ in $(seq "$WAIT"); do
        state=$(k get job "$job" \
            -o jsonpath='{range .status.conditions[?(@.status=="True")]}{.type} {end}')
        [[ "$state" == *Complete* || "$state" == *Failed* ]] && break
        sleep 1
    done
    [[ "$state" == *Complete* ]] \
        || bad "Job $job is not complete after ${WAIT}s (conditions: ${state:-none})" 3
    ok "Job $job is complete"
done

# 4: app in report-sidecar reached proxy on its first try: the kubelet
#    started app only after the startup probe of proxy succeeded.
first=$(k logs job/report-sidecar -c app 2>/dev/null | head -n 1)
[[ "$first" == "app: try 1, proxy answered"* ]] \
    || bad "app in report-sidecar did not reach proxy on its first try: ${first:-no log}" 4
ok "app in report-sidecar reached proxy on its first try"

printf 'checks=%d\n' "$checks"
exit 0
