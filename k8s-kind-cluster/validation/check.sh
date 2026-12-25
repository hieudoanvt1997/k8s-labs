#!/usr/bin/env bash
# Self-check for the kind-cluster lab: which cluster does kubectl talk to?
#
#   validation/check.sh lab           # current context is kind-lab and answers
#   validation/check.sh web           # ... and pod web runs in cluster lab
#   validation/check.sh lab-default   # the exercise: context lab-default
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero:
#   1 wrong or empty current-context, 2 the cluster does not answer,
#   3 pod web is not running in cluster lab, 4 context lab-default is wrong.
set -uo pipefail
want=${1:?usage: check.sh <lab|web|lab-default>}

ctx=$(kubectl config current-context 2>/dev/null)
if [[ "$ctx" != "kind-lab" ]]; then
    echo "NOT YET  current-context is ${ctx:-not set}, expected kind-lab"
    echo "hint     kubectl config get-contexts, then: kubectl config use-context kind-lab"
    exit 1
fi
echo "OK       current-context is kind-lab"

nodes=$(kubectl get nodes -o name --request-timeout=10s 2>/dev/null | sed 's|^node/||' | sort)
if ! grep -qx 'lab-control-plane' <<<"$nodes"; then
    echo "NOT YET  the API server of kind-lab does not answer with the nodes of cluster lab"
    echo "hint     kind get clusters; docker ps --filter name=lab-control-plane"
    exit 2
fi
echo "OK       the API server answers with nodes: $(tr '\n' ' ' <<<"$nodes" | sed 's/ $//')"

if [[ "$want" == "web" ]]; then
    node=$(kubectl get pod web -o jsonpath='{.spec.nodeName}' 2>/dev/null)
    ready=$(kubectl get pod web -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' \
            2>/dev/null)
    if [[ "$node" != lab-* || "$ready" != "True" ]]; then
        echo "NOT YET  pod web is not running in cluster lab (node: ${node:-none})"
        echo "hint     kubectl apply -f manifests/web.yaml, then: kubectl get pod web -o wide"
        exit 3
    fi
    echo "OK       pod web is Ready on node $node"
fi

if [[ "$want" == "lab-default" ]]; then
    base='{.contexts[?(@.name=="lab-default")].context'
    cluster=$(kubectl config view -o jsonpath="$base.cluster}" 2>/dev/null)
    user=$(kubectl config view -o jsonpath="$base.user}" 2>/dev/null)
    ns=$(kubectl config view -o jsonpath="$base.namespace}" 2>/dev/null)
    if [[ "$cluster" != "kind-lab" || "$user" != "kind-lab" || "$ns" != "default" ]]; then
        echo "NOT YET  context lab-default: cluster=${cluster:-none} user=${user:-none}" \
             "namespace=${ns:-none}, expected kind-lab, kind-lab, default"
        echo "hint     kubectl config set-context --help"
        exit 4
    fi
    echo "OK       context lab-default: cluster kind-lab, user kind-lab, namespace default"
fi
