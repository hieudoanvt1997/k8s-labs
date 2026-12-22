#!/usr/bin/env bash
# Self-check for the data lifetime lab. Run it in the lab namespace.
#
#   bash validation/check.sh web      # PVC data, mounted at /data in pod web
#   bash validation/check.sh report   # exercise: PVC report-data at /var/report
#
# The last check passes only when boot.log on the volume holds lines written by
# at least two different pods: the data outlived the pod that wrote it.
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <web|report>}
case "$want" in
web)    app=web;    claim=data;        path=/data ;;
report) app=report; claim=report-data; path=/var/report ;;
*) echo "usage: check.sh <web|report>" >&2; exit 9 ;;
esac

# 1: the PVC exists and is Bound. Binding needs a scheduled pod first: retry.
phase=""
for _ in $(seq 10); do
    phase=$(kubectl get pvc "$claim" -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == Bound ]] && break
    sleep 1
done
if [[ "$phase" != Bound ]]; then
    echo "NOT YET  PVC $claim is ${phase:-missing}, expected Bound"
    echo "hint     data that must outlive a pod needs a PVC; create $claim first"
    exit 1
fi
echo "OK       PVC $claim is Bound"

# 2: a Ready pod of the app (not being deleted) has a volume that uses the PVC.
pod=""; vol=""
for _ in $(seq 30); do
    for p in $(kubectl get pod -l "app=$app" -o name 2>/dev/null); do
        gone=$(kubectl get "$p" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null)
        r=$(kubectl get "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        v=$(kubectl get "$p" -o jsonpath="{.spec.volumes[?(@.persistentVolumeClaim.claimName==\"$claim\")].name}" 2>/dev/null)
        if [[ -z "$gone" && "$r" == True && -n "$v" ]]; then pod=${p#pod/}; vol=$v; break 2; fi
    done
    sleep 1
done
if [[ -z "$pod" ]]; then
    echo "NOT YET  no Ready pod with label app=$app has a volume for PVC $claim"
    echo "hint     add a volume with persistentVolumeClaim.claimName: $claim to the pod template"
    exit 2
fi
echo "OK       pod $pod has volume '$vol' for PVC $claim"

# 3: that volume is mounted where the app writes.
mp=$(kubectl get pod "$pod" -o jsonpath="{.spec.containers[0].volumeMounts[?(@.name==\"$vol\")].mountPath}")
if [[ "$mp" != "$path" ]]; then
    echo "NOT YET  volume '$vol' is mounted at '${mp:-nowhere}', the app writes to $path"
    echo "hint     set volumeMounts[].mountPath of '$vol' to $path"
    exit 3
fi
echo "OK       volume '$vol' is mounted at $path"

# 4: boot.log on the volume has lines from at least two different pods.
n=$(kubectl exec "$pod" -- cat "$path/boot.log" 2>/dev/null | grep -o 'pod=[^ ]*' | sort -u | wc -l)
if (( n < 2 )); then
    echo "NOT YET  $path/boot.log has lines from $n pod(s): no pod has been replaced yet"
    echo "hint     kubectl delete pod -l app=$app, wait for the new pod, run this check again"
    exit 4
fi
echo "OK       $path/boot.log has lines from $n pods: the data outlived its pod"
