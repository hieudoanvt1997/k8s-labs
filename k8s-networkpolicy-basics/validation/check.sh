#!/usr/bin/env bash
# Self-check for the NetworkPolicy lab. Run it in the lab namespace.
#
#   validation/check.sh paths    # api takes connections only on the paths
#                                # it needs: frontend on port 80, monitor on
#                                # port 8080, nothing from batch
#   validation/check.sh health   # ... and monitor also reaches port 80,
#                                # while batch is still shut out
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits:
# 1 batch still reaches api, 2 frontend does not reach api on port 80,
# 3 monitor does not reach api on port 8080, 4 monitor does not reach api
# on port 80, 6 a pod of the lab is not Ready.
set -uo pipefail
usage="usage: check.sh <paths|health>"
want=${1:?$usage}
case "$want" in
    paths|health) ;;
    *) echo "$usage" >&2; exit 9 ;;
esac

# reaches POD PORT: one new connection from POD to Service api on PORT.
reaches() {
    kubectl exec "$1" -- curl -s -m 2 -o /dev/null "http://api:$2" >/dev/null 2>&1
}

# The network plugin needs a few seconds to follow a policy change, so each
# check retries before it reports NOT YET.
open() {
    for _ in 1 2 3 4 5; do reaches "$1" "$2" && return 0; sleep 1; done
    return 1
}
blocked() {
    for _ in 1 2 3 4 5; do reaches "$1" "$2" || return 0; sleep 1; done
    return 1
}

for pod in frontend monitor batch; do
    if ! kubectl wait "pod/$pod" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
        echo "NOT YET  pod $pod is not Ready"
        echo "hint     kubectl apply -f manifests/clients.yaml"
        exit 6
    fi
done
if ! kubectl wait pod -l app=api --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
    echo "NOT YET  the api pod is not Ready"
    echo "hint     kubectl apply -f manifests/api.yaml"
    exit 6
fi

if ! blocked batch 80; then
    echo "NOT YET  batch still reaches api on port 80"
    echo "hint     no NetworkPolicy isolates api yet; one that selects app=api and"
    echo "hint     allows only frontend: kubectl apply -f manifests/allow-frontend.yaml"
    exit 1
fi
echo "OK       batch cannot reach api on port 80"

if [[ "$want" == paths ]]; then
    if ! open frontend 80; then
        echo "NOT YET  frontend does not reach api on port 80"
        echo "hint     kubectl describe networkpolicy: is there a rule from app=frontend"
        echo "hint     on port 80?"
        exit 2
    fi
    echo "OK       frontend reaches api on port 80"
    if ! open monitor 8080; then
        echo "NOT YET  monitor does not reach api on port 8080"
        echo "hint     allow-frontend lets only frontend in, on port 80; add a second policy"
        echo "hint     for monitor: kubectl apply -f manifests/allow-monitor.yaml"
        exit 3
    fi
    echo "OK       monitor reaches api on port 8080"
    exit 0
fi

if ! open monitor 80; then
    echo "NOT YET  monitor does not reach api on port 80"
    echo "hint     add port 80 to the ports of the rule for app=monitor in"
    echo "hint     manifests/allow-monitor.yaml, then kubectl apply -f that file"
    exit 4
fi
echo "OK       monitor reaches api on port 80"
