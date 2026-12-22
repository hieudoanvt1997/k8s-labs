#!/usr/bin/env bash
# Print boot.log from the three places pod web writes to, for the current pod
# of Deployment web (Ready and not being deleted).
#
#   bash validation/show-data.sh
set -uo pipefail
pod=""
for _ in $(seq 60); do
    for p in $(kubectl get pod -l app=web -o name 2>/dev/null); do
        gone=$(kubectl get "$p" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null)
        r=$(kubectl get "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        if [[ -z "$gone" && "$r" == True ]]; then pod=${p#pod/}; break 2; fi
    done
    sleep 1
done
[[ -n "$pod" ]] || { echo "no Ready pod with label app=web" >&2; exit 1; }
echo "current pod: $pod"
for spot in "/scratch  container filesystem" "/cache    emptyDir" "/data     PVC data"; do
    dir=${spot%% *}
    echo "$spot"
    kubectl exec "$pod" -- cat "$dir/boot.log" | sed 's/^/  /'
done
