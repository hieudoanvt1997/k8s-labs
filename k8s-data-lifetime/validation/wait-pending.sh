#!/usr/bin/env bash
# Wait until Deployment <app> has a replacement pod that the scheduler could
# not place: a pod that is not being deleted and whose PodScheduled condition
# is False. Prints nothing; exits 1 after the timeout.
#
#   bash validation/wait-pending.sh web 180
set -uo pipefail
app=${1:?usage: wait-pending.sh <app> [timeout_seconds]}; limit=${2:-180}
tpl='{range .items[*]}{.metadata.deletionTimestamp}{"|"}'
tpl+='{.status.conditions[?(@.type=="PodScheduled")].status}{"\n"}{end}'
for _ in $(seq "$limit"); do
    kubectl get pods -l "app=$app" -o jsonpath="$tpl" | grep -qx '|False' && exit 0
    sleep 1
done
echo "no unschedulable replacement pod of $app after ${limit}s" >&2
exit 1
