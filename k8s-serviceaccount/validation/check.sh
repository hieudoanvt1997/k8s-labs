#!/usr/bin/env bash
# Self-check for the ServiceAccount lab. Run it in the lab namespace.
#
#   validation/check.sh <app> <serviceaccount>
#
# <app> is web (reads ConfigMap flags) or report (lists the pods). Checks, in
# order, whether the app can make its API call as <serviceaccount>, and stops
# at the first check that is not done yet:
#   1  ServiceAccount <serviceaccount> exists and RBAC allows it the call
#   2  every pod of Deployment <app> runs as <serviceaccount>
#   3  the call made from inside the pod gets data back, not an error
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass, 9 usage).
set -uo pipefail
usage="usage: check.sh <web|report> <serviceaccount>"
app=${1:?$usage}
sa=${2:?$usage}
case $app in
    web)    verb=get;  res=configmaps/flags; script=get-flags.sh; want=ConfigMap ;;
    report) verb=list; res=pods;             script=list-pods.sh; want=PodList ;;
    *)      echo "$usage" >&2; exit 9 ;;
esac
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}
user="system:serviceaccount:$ns:$sa"

# Check 1: the ServiceAccount exists and RBAC allows the call. RBAC changes
# reach the API server's cache within a second or two, so retry a little.
allowed=no
if kubectl get serviceaccount "$sa" >/dev/null 2>&1; then
    for _ in $(seq 1 10); do
        allowed=$(kubectl auth can-i "$verb" "$res" --as="$user" 2>/dev/null)
        [[ $allowed == yes ]] && break
        sleep 1
    done
fi
if [[ $allowed != yes ]]; then
    echo "NOT YET  $user may not $verb $res"
    echo "hint     create ServiceAccount $sa, a Role with verb $verb on $res,"
    echo "hint     and a RoleBinding from that Role to the ServiceAccount"
    echo "hint     (see manifests/flags-reader.yaml)"
    exit 1
fi
echo "OK       $user may $verb $res"

# Check 2: the Deployment names the ServiceAccount and no old pod is left.
named=$(kubectl get deployment "$app" -o jsonpath='{.spec.template.spec.serviceAccountName}')
kubectl rollout status deployment/"$app" --timeout=60s >/dev/null 2>&1
# Old pods may still be terminating for a few seconds after the rollout.
for _ in $(seq 1 30); do
    running=$(kubectl get pods -l app="$app" -o jsonpath='{.items[*].spec.serviceAccountName}')
    running=$(tr ' ' '\n' <<<"$running" | sort -u | paste -sd ' ')
    [[ $named == "$sa" && $running == "$sa" ]] && break
    [[ $named != "$sa" ]] && break
    sleep 1
done
if [[ $named != "$sa" || $running != "$sa" ]]; then
    echo "NOT YET  pods of $app run as ServiceAccount: ${running:-none}"
    echo "hint     set serviceAccountName: $sa in the pod template of $app"
    echo "hint     and apply it; a running pod keeps the ServiceAccount it"
    echo "hint     was created with, so the Deployment must make new pods"
    exit 2
fi
echo "OK       pods of $app run as ServiceAccount $sa"

# Check 3: the call itself, from inside the pod, with the pod's token.
kind=""
for _ in $(seq 1 5); do
    body=$(kubectl exec deploy/"$app" -- sh /client/"$script" 2>/dev/null)
    kind=$(jq -r '.kind // empty' <<<"$body" 2>/dev/null)
    [[ $kind == "$want" ]] && break
    sleep 1
done
if [[ $kind != "$want" ]]; then
    echo "NOT YET  $script in $app got: $(jq -r '.message // .kind' <<<"$body" 2>/dev/null)"
    echo "hint     the pod sends the token of the ServiceAccount it runs as"
    exit 3
fi
echo "OK       $script in $app got a $want"
