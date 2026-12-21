#!/usr/bin/env bash
# Self-check for the PVC binding lab. Run it in the lab namespace.
#
#   bash validation/check.sh running   # PVC data Bound, pod web Ready, /data on that volume
#   bash validation/check.sh report    # exercise: PVC report-data Bound, pod report Ready
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <running|report>}
case "$want" in
running) app=web;    claim=data ;;
report)  app=report; claim=report-data ;;
*) echo "usage: check.sh <running|report>" >&2; exit 9 ;;
esac

# 1: the PVC is Bound. Binding finishes a few seconds after a pod that uses the
# PVC is scheduled: retry.
phase=""
for _ in $(seq 10); do
    phase=$(kubectl get pvc "$claim" -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == Bound ]] && break
    sleep 1
done
if [[ "$phase" != Bound ]]; then
    echo "NOT YET  PVC $claim is ${phase:-missing}, expected Bound"
    echo "hint     read the events of the PVC itself, not only of the pod:"
    echo "hint     bash validation/events.sh pvc/$claim"
    exit 1
fi
echo "OK       PVC $claim is Bound"

# 2: a Ready pod of the app uses that PVC.
pod=""
for _ in $(seq 30); do
    for p in $(kubectl get pod -l "app=$app" -o name 2>/dev/null); do
        r=$(kubectl get "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
        c=$(kubectl get "$p" -o jsonpath='{.spec.volumes[*].persistentVolumeClaim.claimName}')
        if [[ "$r" == True && " $c " == *" $claim "* ]]; then pod=${p#pod/}; break 2; fi
    done
    sleep 1
done
if [[ -z "$pod" ]]; then
    echo "NOT YET  no Ready pod with label app=$app uses PVC $claim"
    echo "hint     bash validation/events.sh \$(kubectl get pod -l app=$app -o name | head -n 1)"
    exit 2
fi
echo "OK       a Ready pod of $app uses PVC $claim"

[[ "$want" == running ]] || exit 0

# 3: /data in the web pod is the mounted volume, not the container's own disk.
if ! kubectl exec "$pod" -- grep -qs ' /data ' /proc/mounts; then
    echo "NOT YET  /data in pod $pod is not a mount: files there are lost with the container"
    echo "hint     compare volumeMounts[].mountPath in manifests/web.yaml with /data"
    exit 3
fi
line=$(kubectl exec "$pod" -- head -n 1 /data/hello.txt 2>/dev/null)
echo "OK       /data is mounted from the PVC and holds: ${line:-<empty>}"
