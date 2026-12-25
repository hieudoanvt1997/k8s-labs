#!/usr/bin/env bash
# Self-check for the CronJob lab, run in the namespace of the current context.
#
#   validation/check.sh <cronjob>
#
# Passes when the CronJob never runs two Jobs at once and skips a run that
# would start too late. Prints one OK line per check, or NOT YET with a hint,
# and exits non-zero:
#   1 the CronJob is missing
#   2 concurrencyPolicy is not Forbid
#   3 startingDeadlineSeconds is not set
#   4 the CronJob has not created a Job yet (waits up to 70 s for the next minute)
#   5 more than one Job of the CronJob is running
set -uo pipefail
cj=${1:?usage: check.sh <cronjob>}

if ! kubectl get cronjob "$cj" -o name >/dev/null 2>&1; then
    echo "NOT YET  CronJob $cj does not exist"
    echo "hint     kubectl apply -f manifests/<file>.yaml"
    exit 1
fi
echo "OK       CronJob $cj exists"

policy=$(kubectl get cronjob "$cj" -o jsonpath='{.spec.concurrencyPolicy}')
if [[ "$policy" != "Forbid" ]]; then
    if [[ "$policy" == "Replace" ]]; then
        echo "NOT YET  $cj has concurrencyPolicy Replace: a new run deletes the one still running"
    else
        echo "NOT YET  $cj has concurrencyPolicy ${policy:-Allow}: a new run starts while the last one runs"
    fi
    echo "hint     set spec.concurrencyPolicy: Forbid"
    exit 2
fi
echo "OK       $cj has concurrencyPolicy Forbid"

deadline=$(kubectl get cronjob "$cj" -o jsonpath='{.spec.startingDeadlineSeconds}')
if [[ -z "$deadline" ]]; then
    echo "NOT YET  $cj has no startingDeadlineSeconds: a blocked run starts late, however late"
    echo "hint     set spec.startingDeadlineSeconds, for example 20"
    exit 3
fi
echo "OK       $cj skips a run that cannot start within ${deadline}s"

# The first Job only comes at the next scheduled minute.
last=""
for _ in $(seq 70); do
    last=$(kubectl get cronjob "$cj" -o jsonpath='{.status.lastScheduleTime}')
    [[ -n "$last" ]] && break
    sleep 1
done
if [[ -z "$last" ]]; then
    echo "NOT YET  $cj has not created a Job yet"
    echo "hint     wait for the next minute; if spec.suspend is true, set it to false"
    exit 4
fi
echo "OK       $cj created a Job for the scheduled time $last"

running=$(kubectl get cronjob "$cj" -o jsonpath='{.status.active[*].name}' | wc -w)
if [[ "$running" -gt 1 ]]; then
    echo "NOT YET  $running Jobs of $cj are running at the same time"
    echo "hint     wait until the older Jobs finish: kubectl get jobs -l cronjob=$cj"
    exit 5
fi
echo "OK       $cj runs at most one Job at a time ($running running now)"
