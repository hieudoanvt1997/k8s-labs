#!/usr/bin/env bash
# Self-check for the job-backofflimit lab: Job <job> failed with
# BackoffLimitExceeded. Can you still read the log of every failed run?
#
#   validation/check.sh onfailure   # the Job of the lab setup
#   validation/check.sh never       # after kubectl apply -f manifests/job-never.yaml
#   validation/check.sh import      # the exercise
#
# Three checks: the Job failed with BackoffLimitExceeded, it left one Failed pod
# per run (backoffLimit + 1), and each of those pods still has its log.
# Prints one OK or NOT YET line per check, a hint under each NOT YET, and exits
# non-zero until all pass: 1 no Job or the Job did not fail with
# BackoffLimitExceeded, 2 not one Failed pod per run, 3 a pod without a log.
set -uo pipefail
usage="usage: check.sh <job> [namespace]"
job=${1:?$usage}
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }
sel="batch.kubernetes.io/job-name=$job"

if ! k get job "$job" >/dev/null 2>&1; then
    echo "NOT YET  no job/$job in this namespace"
    echo "hint     kubectl apply -f manifests/job-$job.yaml"
    exit 1
fi

# The Job controller waits longer before each rerun (10s, 20s, ...): give the
# Job up to 90 seconds to reach a Failed or Complete condition.
conds='{range .status.conditions[?(@.status=="True")]}{.type} {.reason}{"\n"}{end}'
end=""
for _ in $(seq 45); do
    end=$(k get job "$job" -o jsonpath="$conds" 2>/dev/null | grep -E '^(Failed|Complete)( |$)' | head -n 1)
    [[ -n "$end" ]] && break
    sleep 2
done
limit=$(k get job "$job" -o jsonpath='{.spec.backoffLimit}')
policy=$(k get job "$job" -o jsonpath='{.spec.template.spec.restartPolicy}')
if [[ -z "$end" ]]; then
    echo "NOT YET  job/$job has not finished yet"
    echo "hint     kubectl wait --for=condition=Failed job/$job --timeout=180s"
    exit 1
elif [[ "$end" == Complete* ]]; then
    echo "NOT YET  job/$job completed: there is no failed run to read"
    echo "hint     the program in the pod template must exit with a non-zero code"
    exit 1
elif [[ "$end" != "Failed BackoffLimitExceeded" ]]; then
    echo "NOT YET  job/$job failed with ${end#Failed }, expected BackoffLimitExceeded"
    echo "hint     kubectl describe job $job"
    exit 1
fi
echo "OK       job/$job failed: BackoffLimitExceeded (backoffLimit $limit, restartPolicy $policy)"

# One line per pod: name/phase. Pods being deleted are ignored, and the list
# must look the same on 3 polls in a row.
rows='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/{.status.phase}{"\n"}{end}'
pods=""; last="-"; streak=0
for _ in $(seq 10); do
    pods=$(k get pods -l "$sel" -o jsonpath="$rows" 2>/dev/null | awk -F/ '$2 == "" {print $1 "/" $3}' | sort)
    if [[ "$pods" == "$last" ]]; then
        (( ++streak >= 2 )) && break
    else
        streak=0
    fi
    last=$pods
    sleep 1
done
want=$((limit + 1))
total=$(grep -c . <<<"$pods")
failed=$(grep -c '/Failed$' <<<"$pods")
if [[ "$total" != "$want" || "$failed" != "$want" ]]; then
    echo "NOT YET  job/$job left $total pods ($failed Failed), expected $want Failed pods, one per run"
    if [[ "$policy" == OnFailure ]]; then
        echo "hint     restartPolicy OnFailure reruns the container inside one pod, and the Job"
        echo "hint     controller deletes that pod when the Job fails: use restartPolicy Never"
        echo "hint     (the pod template of a Job cannot change: delete the Job, apply it again)"
    else
        echo "hint     kubectl get events --field-selector involvedObject.name=$job"
    fi
    exit 2
fi
echo "OK       job/$job left $want Failed pods, one per run"

line=""
for name in $(grep '/Failed$' <<<"$pods" | cut -d/ -f1); do
    line=$(k logs "$name" 2>/dev/null | tail -n 1)
    if [[ -z "$line" ]]; then
        echo "NOT YET  pod $name has no log to read"
        echo "hint     kubectl logs only shows what the program writes to stdout and stderr"
        exit 3
    fi
done
echo "OK       the log of each of the $want runs is readable: $line"
exit 0
