#!/usr/bin/env bash
# Checks for the k8s-job-backofflimit lesson.
#
#   0  all checks pass
#   1  Job never did not fail because of backoffLimit (completed, timed out, or
#      another reason)
#   2  Job never did not leave exactly backoffLimit+1 Failed pods: the Job
#      controller no longer creates a new pod for every rerun (e.g. restartPolicy
#      OnFailure)
#   3  Job onfailure did not fail because of backoffLimit, or the Job controller
#      created more than one pod for it (e.g. restartPolicy Never)
#   9  tool error
#
# Usage: job-backofflimit.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-150}
# The Job fails after three runs 10s and 20s apart: the negative timeout (45s)
# is not enough, and timing out would wrongly return code 1.
(( WAIT < 150 )) && WAIT=150
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot connect to the cluster" 9

# Prints "Failed <reason>", "Complete", or nothing while the Job has not finished.
job_end() {
    kubectl -n "$NS" get job "$1" -o jsonpath='{range .status.conditions[?(@.status=="True")]}{.type} {.reason}{"\n"}{end}' 2>/dev/null \
        | grep -E '^(Failed|Complete) ' | head -1
}
wait_end() {
    local job=$1 deadline=$((SECONDS + WAIT)) st=""
    while (( SECONDS < deadline )); do
        st=$(job_end "$job")
        [[ -n "$st" ]] && break
        sleep 2
    done
    printf '%s' "$st"
}
pods_of() {
    kubectl -n "$NS" get pods -l "batch.kubernetes.io/job-name=$1" \
        -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}' 2>/dev/null
}

kubectl -n "$NS" get job never >/dev/null 2>&1 || bad "job/never not found" 1
st=$(wait_end never)
[[ "$st" == "Failed BackoffLimitExceeded" ]] \
    || bad "job/never ended with '${st:-not finished after ${WAIT}s}', not Failed BackoffLimitExceeded" 1
ok "job/never: Failed BackoffLimitExceeded"

limit=$(kubectl -n "$NS" get job never -o jsonpath='{.spec.backoffLimit}')
want=$((limit + 1))
failed=$(pods_of never | grep -c '^Failed$')
total=$(pods_of never | grep -c .)
[[ "$failed" == "$want" && "$total" == "$want" ]] \
    || bad "job/never has $total pods left ($failed Failed), need exactly $want Failed pods (backoffLimit+1)" 2
ok "job/never left $want Failed pods"

restarts=$(kubectl -n "$NS" get pods -l batch.kubernetes.io/job-name=never \
             -o jsonpath='{.items[*].status.containerStatuses[0].restartCount}' | tr ' ' '\n' | sort -u)
[[ "$restarts" == "0" ]] || bad "a pod of job/never had its container restarted (restartCount: $restarts)" 2
ok "kubelet restarted no container in any pod of job/never"

kubectl -n "$NS" get job onfailure >/dev/null 2>&1 || bad "job/onfailure not found" 3
st=$(wait_end onfailure)
[[ "$st" == "Failed BackoffLimitExceeded" ]] \
    || bad "job/onfailure ended with '${st:-not finished after ${WAIT}s}', not Failed BackoffLimitExceeded" 3
ok "job/onfailure: Failed BackoffLimitExceeded"

# The Job controller records a SuccessfulCreate event on the Job for every pod it
# creates. The pod may be deleted already, the event is still there.
created=$(kubectl -n "$NS" get events --field-selector involvedObject.kind=Job,involvedObject.name=onfailure,reason=SuccessfulCreate \
            -o jsonpath='{range .items[*]}{.count}{"\n"}{end}' 2>/dev/null | awk '{s+=$1} END {print s+0}')
left=$(pods_of onfailure | grep -c .)
[[ "$created" == "1" && "$left" -le 1 ]] \
    || bad "job/onfailure: the Job controller created $created pods, $left left: the reruns are not inside one pod" 3
ok "job/onfailure: the Job controller created only 1 pod, $left left"

printf 'checks=%d\n' "$checks"
exit 0
