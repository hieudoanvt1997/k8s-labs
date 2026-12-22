#!/usr/bin/env bash
# Grader for the k8s-data-lifetime lesson, in the end state of the lesson (the
# exercise): Deployment report keeps /var/report on PVC report-data, and the
# log there outlived at least one pod.
#
#   0  all checks pass
#   1  PVC report-data is not Bound (missing, or no pod uses it)
#   2  no Ready pod with label app=report has a volume for PVC report-data
#   3  that volume is not mounted at /var/report: the app writes to the container disk
#   4  /var/report/boot.log has lines from fewer than two pods
#   9  tool error
#
# Usage: data-lifetime.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: PVC report-data Bound. WaitForFirstConsumer needs a scheduled pod: wait.
deadline=$((SECONDS + WAIT)); phase=""
while (( SECONDS < deadline )); do
    phase=$(k get pvc report-data -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == Bound ]] && break
    sleep 2
done
[[ "$phase" == Bound ]] || bad "PVC report-data is not Bound (phase='$phase')" 1
ok "PVC report-data is Bound"

# 2: a Ready pod labelled app=report, not being deleted, with a volume for the claim.
pod=""; vol=""
while (( SECONDS < deadline )); do
    for p in $(k get pod -l app=report -o name 2>/dev/null); do
        gone=$(k get "$p" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null)
        r=$(k get "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        v=$(k get "$p" -o jsonpath='{.spec.volumes[?(@.persistentVolumeClaim.claimName=="report-data")].name}' 2>/dev/null)
        if [[ -z "$gone" && "$r" == True && -n "$v" ]]; then pod=${p#pod/}; vol=$v; break 2; fi
    done
    sleep 2
done
[[ -n "$pod" ]] || bad "no Ready pod with label app=report has a volume for PVC report-data" 2
ok "pod $pod has volume '$vol' for PVC report-data"

# 3: the volume is mounted at /var/report, where the app writes.
mp=$(k get pod "$pod" -o jsonpath="{.spec.containers[0].volumeMounts[?(@.name==\"$vol\")].mountPath}")
[[ "$mp" == /var/report ]] || bad "volume '$vol' is mounted at '${mp:-nowhere}', not /var/report" 3
ok "volume '$vol' is mounted at /var/report"

# 4: the log on the volume has lines from at least two pods.
n=$(k exec "$pod" -- cat /var/report/boot.log 2>/dev/null | grep -o 'pod=[^ ]*' | sort -u | wc -l)
(( n >= 2 )) || bad "/var/report/boot.log has lines from $n pod(s), expected at least 2" 4
ok "/var/report/boot.log has lines from $n pods"

printf 'checks=%d\n' "$checks"
exit 0
