#!/usr/bin/env bash
# Self-check for the kubectl-yaml lab, run in the namespace of the current context.
#
#   validation/check.sh web   # pod web exists and kubectl apply keeps a record of it
#   validation/check.sh v2    # ... and its labels match manifests/web-v2.yaml
#   validation/check.sh api   # the exercise: pod api runs with port 80 named http
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero:
#   1 pod web is missing, 2 pod web has no last-applied record,
#   3 the labels of pod web differ from web-v2.yaml, 4 pod api is missing,
#   5 the port of pod api is wrong, 6 pod api is not Ready.
set -uo pipefail
want=${1:?usage: check.sh <web|v2|api>}
record='{.metadata.annotations.kubectl\.kubernetes\.io/last-applied-configuration}'

if [[ "$want" == "web" || "$want" == "v2" ]]; then
    if ! kubectl get pod web -o name >/dev/null 2>&1; then
        echo "NOT YET  pod web does not exist"
        echo "hint     kubectl apply -f manifests/web.yaml"
        exit 1
    fi
    echo "OK       pod web exists"

    if [[ -z "$(kubectl get pod web -o jsonpath="$record" 2>/dev/null)" ]]; then
        echo "NOT YET  pod web has no last-applied-configuration annotation"
        echo "hint     it was made with kubectl create; run kubectl apply -f on the same file"
        exit 2
    fi
    echo "OK       pod web has the last-applied-configuration annotation"
fi

if [[ "$want" == "v2" ]]; then
    labels=$(kubectl get pod web -o jsonpath='{.metadata.labels}' 2>/dev/null)
    if [[ "$labels" != '{"app":"web","track":"stable"}' ]]; then
        echo "NOT YET  labels of pod web are $labels, expected app=web,track=stable"
        echo "hint     kubectl apply -f manifests/web-v2.yaml"
        exit 3
    fi
    echo "OK       labels of pod web match manifests/web-v2.yaml: app=web,track=stable"
fi

if [[ "$want" == "api" ]]; then
    if ! kubectl get pod api -o name >/dev/null 2>&1; then
        echo "NOT YET  pod api does not exist"
        echo "hint     read the error of kubectl apply -f manifests/api.yaml, then fix the file"
        exit 4
    fi
    echo "OK       pod api exists"

    port=$(kubectl get pod api -o jsonpath='{.spec.containers[0].ports[0].containerPort}')
    name=$(kubectl get pod api -o jsonpath='{.spec.containers[0].ports[0].name}')
    if [[ "$port" != "80" || "$name" != "http" ]]; then
        echo "NOT YET  port of pod api: containerPort=${port:-none} name=${name:-none}," \
             "expected 80 and http"
        echo "hint     kubectl explain pod.spec.containers.ports"
        exit 5
    fi
    echo "OK       pod api has containerPort 80 named http"

    if ! kubectl wait pod/api --for=condition=Ready --timeout=60s >/dev/null 2>&1; then
        echo "NOT YET  pod api is not Ready"
        echo "hint     kubectl describe pod api"
        exit 6
    fi
    echo "OK       pod api is Ready"
fi
