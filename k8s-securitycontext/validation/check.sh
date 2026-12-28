#!/usr/bin/env bash
# Self-check for the SecurityContext lab. Run it in the lab namespace.
#
#   validation/check.sh <web|report>
#
# Checks, in order, the main process of the Deployment's pod, and stops at
# the first check that is not done yet:
#   1  the newest pods of the Deployment run, and no old pod is left
#   2  the process holds no Linux capability (CapEff and CapBnd are 0)
#   3  the process runs as a non-root user, and runAsNonRoot is set
#   4  the root filesystem is mounted read-only, and the app still answers
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass, 9 usage).
set -uo pipefail
usage="usage: check.sh <web|report>"
app=${1:?$usage}
case $app in web|report) ;; *) echo "$usage" >&2; exit 9 ;; esac
kubectl get deployment "$app" >/dev/null 2>&1 || { echo "no Deployment $app" >&2; exit 9; }

# Check 1: rollout done, and old pods gone (kubectl exec deploy/... could
# still pick an old pod while it terminates).
done=no
if kubectl rollout status deployment/"$app" --timeout=20s >/dev/null 2>&1; then
    want=$(kubectl get deployment "$app" -o jsonpath='{.spec.replicas}')
    for _ in $(seq 1 30); do
        have=$(kubectl get pods -l app="$app" -o name | wc -l)
        [[ $have == "$want" ]] && { done=yes; break; }
        sleep 1
    done
fi
if [[ $done != yes ]]; then
    newest='{.items[-1:].status.containerStatuses[0].state.waiting.reason}'
    reason=$(kubectl get pods -l app="$app" --sort-by=.metadata.creationTimestamp \
               -o jsonpath="$newest")
    echo "NOT YET  the newest pod of $app is not running: ${reason:-not ready}"
    echo "hint     kubectl get events --field-selector reason=Failed for errors"
    echo "hint     of the kubelet, kubectl logs <pod> for errors of the app"
    exit 1
fi
echo "OK       pods of $app run the current pod template"

status=$(kubectl exec deploy/"$app" -- cat /proc/1/status)
eff=$(awk '$1 == "CapEff:" {print $2}' <<<"$status")
bnd=$(awk '$1 == "CapBnd:" {print $2}' <<<"$status")
uid=$(awk '$1 == "Uid:" {print $2}' <<<"$status")

# Check 2: no capability at all, now or later.
if (( 16#$eff != 0 || 16#$bnd != 0 )); then
    echo "NOT YET  the process of $app holds capabilities (CapEff $eff, CapBnd $bnd)"
    echo "hint     securityContext.capabilities.drop: [ALL] in the container"
    exit 2
fi
echo "OK       the process of $app holds no capability"

# Check 3: a non-root uid, and runAsNonRoot so the kubelet refuses root.
tpl='{.spec.template.spec'
jp="$tpl.containers[0].securityContext.runAsNonRoot}$tpl.securityContext.runAsNonRoot}"
nonroot=$(kubectl get deployment "$app" -o jsonpath="$jp")
if [[ $uid == 0 || $nonroot != *true* ]]; then
    echo "NOT YET  the process of $app runs as uid $uid, runAsNonRoot: ${nonroot:-unset}"
    echo "hint     runAsNonRoot: true and runAsUser: <non-zero uid> in the container"
    echo "hint     (runAsNonRoot alone only checks; it does not change the user)"
    exit 3
fi
echo "OK       the process of $app runs as uid $uid, runAsNonRoot: true"

# Check 4: root filesystem read-only, app still serving on port 8080.
root=$(kubectl exec deploy/"$app" -- awk '$2 == "/" {split($4, o, ","); print o[1]}' /proc/mounts)
page=""
for _ in $(seq 1 5); do
    page=$(kubectl exec deploy/"$app" -- wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
if [[ $root != ro || -z $page ]]; then
    echo "NOT YET  root filesystem of $app: ${root:-unknown}, app answer: ${page:-none}"
    echo "hint     readOnlyRootFilesystem: true in the container, and an emptyDir"
    echo "hint     volume mounted where the app writes"
    exit 4
fi
echo "OK       root filesystem of $app is ro, the app answers: $page"
