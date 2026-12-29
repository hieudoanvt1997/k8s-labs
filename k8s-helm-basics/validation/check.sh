#!/usr/bin/env bash
# Self-check for the Helm lab. Run it in the lab namespace.
#
#   validation/check.sh <message>
#
# Checks, in order, and stops at the first check that is not done yet:
#   1  the newest revision of release web is deployed (read from the labels
#      of the Secrets helm stores, one per revision)
#   2  Deployment web has rolled out: every pod runs the current template
#   3  the app answers with <message>
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass, 9 usage).
set -uo pipefail
want=${1:?usage: check.sh <message>}

# Check 1: one Secret per revision, labels name, version and status.
jp='{range .items[*]}{.metadata.labels.version} {.metadata.labels.status}{"\n"}{end}'
revs=$(kubectl get secrets -l owner=helm,name=web -o jsonpath="$jp" | sort -n)
if [[ -z $revs ]]; then
    echo "NOT YET  release web has no revision in this namespace"
    echo "hint     helm install web charts/web"
    exit 1
fi
read -r rev status <<<"$(tail -n 1 <<<"$revs")"
if [[ $status != deployed ]]; then
    deployed=$(awk '$2 == "deployed" {print $1}' <<<"$revs")
    echo "NOT YET  newest revision $rev of release web is $status" \
         "(deployed: ${deployed:-none})"
    echo "hint     helm history web shows every revision; helm rollback web <revision>"
    echo "hint     or a new helm upgrade makes a new revision"
    exit 1
fi
echo "OK       newest revision $rev of release web is deployed"

# Check 2: rollout done, and no pod of an older template left.
done=no
if kubectl rollout status deployment/web --timeout=20s >/dev/null 2>&1; then
    replicas=$(kubectl get deployment web -o jsonpath='{.spec.replicas}')
    for _ in $(seq 1 30); do
        have=$(kubectl get pods -l app=web -o name | wc -l)
        [[ $have == "$replicas" ]] && { done=yes; break; }
        sleep 1
    done
fi
if [[ $done != yes ]]; then
    newest='{.items[-1:].metadata.name} {.items[-1:].status.phase}'
    read -r pod phase <<<"$(kubectl get pods -l app=web \
        --sort-by=.metadata.creationTimestamp -o jsonpath="$newest")"
    echo "NOT YET  Deployment web has not rolled out: newest pod $pod is $phase"
    echo "hint     kubectl get events --field-selector involvedObject.name=$pod"
    echo "hint     helm upgrade --wait makes helm wait for the pods before deployed"
    exit 2
fi
echo "OK       Deployment web has rolled out, all $replicas pod(s) ready"

# Check 3: the app answers with the wanted message.
page=""
for _ in $(seq 1 5); do
    page=$(kubectl exec deploy/web -- wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
if [[ $page != "$want" ]]; then
    echo "NOT YET  the app answers '${page:-nothing}', not '$want'"
    echo "hint     helm get values web shows the values of the newest revision"
    exit 3
fi
echo "OK       the app answers $page"
