#!/usr/bin/env bash
# Self-check for the first-pod lab, run in the namespace of the current context.
#
#   validation/check.sh running     # pod web exists and is Ready
#   validation/check.sh restarted   # ... and its container has been restarted
#   validation/check.sh served      # the exercise: ... and its log has 3 requests
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero:
#   1 pod web is missing, 2 pod web is not Ready,
#   3 the container of pod web was never restarted,
#   4 the log of pod web has fewer than 3 requests.
set -uo pipefail
want=${1:?usage: check.sh <running|restarted|served>}

if ! kubectl get pod web -o name >/dev/null 2>&1; then
    echo "NOT YET  pod web does not exist"
    echo "hint     kubectl apply -f manifests/web.yaml"
    exit 1
fi
echo "OK       pod web exists"

# The container may still be starting: give it a few seconds.
if ! kubectl wait pod/web --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
    echo "NOT YET  pod web is not Ready"
    echo "hint     kubectl get pod web, then kubectl describe pod web"
    exit 2
fi
echo "OK       pod web is Ready"

if [[ "$want" == "restarted" ]]; then
    restarts=$(kubectl get pod web -o jsonpath='{.status.containerStatuses[0].restartCount}')
    if [[ "${restarts:-0}" -lt 1 ]]; then
        echo "NOT YET  the container of pod web has restartCount 0"
        echo "hint     kubectl exec web -- nginx -s quit"
        exit 3
    fi
    echo "OK       the container of pod web was restarted $restarts time(s)"
fi

if [[ "$want" == "served" ]]; then
    count=$(kubectl logs web 2>/dev/null | grep -c '"GET / HTTP/1.1" 200')
    if [[ "$count" -lt 3 ]]; then
        echo "NOT YET  the log of pod web has $count request(s), expected at least 3"
        echo "hint     kubectl exec web -- curl -s -o /dev/null http://localhost/"
        exit 4
    fi
    echo "OK       the log of pod web has $count requests"
fi
