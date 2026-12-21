#!/usr/bin/env bash
# Grader for the k8s-pvc-binding lesson, in the end state of the lesson:
# PVC data is Bound, a Ready pod of Deployment web uses it, and /data in that
# pod is the mounted volume.
#
#   0  all checks pass
#   1  PVC data is not Bound (wrong StorageClass, or no pod uses it yet)
#   2  no Ready pod with label app=web uses PVC data
#   3  /data in the web pod is not a mount: the app writes to the container disk
#   9  tool error
#
# Usage: pvc-binding.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: PVC data Bound. With a WaitForFirstConsumer class this needs a scheduled
# pod first, so wait.
deadline=$((SECONDS + WAIT)); phase=""
while (( SECONDS < deadline )); do
    phase=$(k get pvc data -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == Bound ]] && break
    sleep 2
done
[[ "$phase" == Bound ]] || bad "PVC data is not Bound (phase='$phase')" 1
ok "PVC data is Bound"

# 2: a Ready pod labelled app=web whose volumes include claim data.
pod=""
while (( SECONDS < deadline )); do
    for p in $(k get pod -l app=web -o name 2>/dev/null); do
        r=$(k get "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        c=$(k get "$p" -o jsonpath='{.spec.volumes[*].persistentVolumeClaim.claimName}' 2>/dev/null)
        if [[ "$r" == True && " $c " == *" data "* ]]; then pod=${p#pod/}; break 2; fi
    done
    sleep 2
done
[[ -n "$pod" ]] || bad "no Ready pod with label app=web uses PVC data" 2
ok "pod $pod is Ready and uses PVC data"

# 3: /data must be a mount point inside the container.
k exec "$pod" -- grep -qs ' /data ' /proc/mounts \
    || bad "/data in pod $pod is not a mount" 3
ok "/data in pod $pod is the mounted volume"

printf 'checks=%d\n' "$checks"
exit 0
