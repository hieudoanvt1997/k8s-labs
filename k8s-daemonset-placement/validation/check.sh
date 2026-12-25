#!/usr/bin/env bash
# Self-check for the DaemonSet lab, run in the namespace of the current context.
#
#   validation/check.sh <daemonset>
#
# Passes when every node of the cluster runs one ready pod of the DaemonSet.
# Prints an OK line for each node that has a ready pod, and NOT YET with a
# hint for each node that has not. Exits non-zero when a check fails:
#   1 the DaemonSet is missing
#   2 a node has no pod of the DaemonSet
#   3 a pod of the DaemonSet is not ready
set -uo pipefail
ds=${1:?usage: check.sh <daemonset>}

if ! kubectl get daemonset "$ds" -o name >/dev/null 2>&1; then
    echo "NOT YET  DaemonSet $ds does not exist"
    echo "hint     kubectl apply -f manifests/$ds.yaml"
    exit 1
fi
echo "OK       DaemonSet $ds exists"

# After a change, the DaemonSet controller and the scheduler need a moment:
# wait up to 60 s until every pod the controller wants is up to date and ready.
st='{.metadata.generation}/{.status.observedGeneration}/{.status.desiredNumberScheduled}'
st+='/{.status.updatedNumberScheduled}/{.status.numberReady}'
for _ in $(seq 60); do
    IFS=/ read -r gen seen want updated ready <<<"$(kubectl get daemonset "$ds" -o jsonpath="$st")"
    [[ "$gen" == "$seen" && "${want:-0}" == "${updated:-0}" && "${want:-0}" == "${ready:-0}" ]] && break
    sleep 1
done

# The pods of the DaemonSet, one line each: node, pod, Ready condition.
# Pods that are being deleted are left out.
sel=$(kubectl get daemonset "$ds" -o jsonpath='{.spec.selector.matchLabels}' | sed -E 's/[{}"]//g; s/:/=/g')
row='{.spec.nodeName}{"\t"}{.metadata.name}{"\t"}{.status.conditions[?(@.type=="Ready")].status}'
row+='{"\t"}{.metadata.deletionTimestamp}{"\n"}'
pods=$(kubectl get pods -l "$sel" -o jsonpath="{range .items[*]}$row{end}" | awk -F'\t' '$4 == ""')

# Every node, one line each: name|spec.unschedulable|taints as key:effect.
# The separator is not whitespace, so empty fields stay in place.
nrow='{.metadata.name}|{.spec.unschedulable}|{range .spec.taints[*]}{.key}:{.effect} {end}{"\n"}'
nodes=$(kubectl get nodes -o jsonpath="{range .items[*]}$nrow{end}")

missing=0; notready=0
while IFS='|' read -r node unsched taints; do
    [[ -z "$node" ]] && continue
    line=$(awk -F'\t' -v n="$node" '$1 == n' <<<"$pods" | head -n 1)
    if [[ -z "$line" ]]; then
        missing=1
        # Taints that keep a pod off the node, except the one a cordon adds:
        # the DaemonSet controller tolerates that one on every pod it creates.
        blocking=$(tr ' ' '\n' <<<"$taints" | grep -E ':(NoSchedule|NoExecute)$' \
            | grep -v '^node.kubernetes.io/unschedulable:' | paste -sd, -)
        if [[ -n "$blocking" ]]; then
            echo "NOT YET  no $ds pod on $node, taint $blocking is not tolerated"
            echo "hint     add a toleration for it under spec.template.spec.tolerations"
        else
            echo "NOT YET  no $ds pod on $node"
            echo "hint     kubectl get events --field-selector involvedObject.name=$ds"
        fi
        continue
    fi
    IFS=$'\t' read -r _ pod podready _ <<<"$line"
    if [[ "$podready" != "True" ]]; then
        notready=1
        echo "NOT YET  $pod on $node is not ready"
        echo "hint     kubectl describe pod $pod"
        continue
    fi
    note=""
    [[ "$unsched" == "true" ]] && note=" (node cordoned)"
    echo "OK       $pod runs on $node$note"
done <<<"$nodes"

(( missing )) && exit 2
(( notready )) && exit 3
exit 0
