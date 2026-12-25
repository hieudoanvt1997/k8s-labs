#!/usr/bin/env bash
# Grader for the k8s-cronjob lesson, in the end state of the lesson: the reader
# fixed CronJob backup so that its runs never overlap (concurrencyPolicy
# Forbid) and a run that starts too late is skipped (startingDeadlineSeconds),
# and the CronJob has created at least one Job since.
#
#   0  all checks pass
#   1  CronJob backup is missing
#   2  concurrencyPolicy of backup is not Forbid
#   3  startingDeadlineSeconds of backup is not set
#   4  backup has not created a Job within the wait
#   9  tool error
#
# Usage: cronjob.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: the CronJob exists.
k get cronjob backup -o name >/dev/null 2>&1 || bad "CronJob backup not found in namespace $NS" 1
ok "CronJob backup exists in namespace $NS"

# 2: runs never overlap.
policy=$(k get cronjob backup -o jsonpath='{.spec.concurrencyPolicy}')
[[ "$policy" == "Forbid" ]] || bad "concurrencyPolicy of backup is ${policy:-Allow}, expected Forbid" 2
ok "concurrencyPolicy of backup is Forbid"

# 3: a late run is skipped instead of starting whenever the last one ends.
deadline=$(k get cronjob backup -o jsonpath='{.spec.startingDeadlineSeconds}')
[[ -n "$deadline" ]] || bad "startingDeadlineSeconds of backup is not set" 3
ok "startingDeadlineSeconds of backup is ${deadline}"

# 4: the CronJob controller has created a Job for it.
last=""
for _ in $(seq "$WAIT"); do
    last=$(k get cronjob backup -o jsonpath='{.status.lastScheduleTime}')
    [[ -n "$last" ]] && break
    sleep 1
done
[[ -n "$last" ]] || bad "backup has not created a Job after ${WAIT}s" 4
ok "backup created a Job for the scheduled time $last"

printf 'checks=%d\n' "$checks"
exit 0
