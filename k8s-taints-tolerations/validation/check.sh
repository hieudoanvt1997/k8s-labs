#!/usr/bin/env bash
# Self-check for the taints and tolerations lab. Run it in the lab namespace.
#
#   bash validation/check.sh
#
# Lists every pod of the namespace with the node it runs on:
#   OK       <pod> on <node>
#   OK       <pod> on <node>, does not tolerate <taint>
#                                   the node got a NoSchedule taint after the
#                                   pod was placed; the pod keeps running
#   NOT YET  <pod> has no node      followed by the scheduler's reason and the
#                                   taints of the worker nodes
#   NOT YET  <pod> runs on <node>, not on a node labelled dedicated=batch
#                                   a pod of team batch (label team=batch)
#                                   that landed outside the dedicated node
#   NOT YET  <pod> is not ready
# Exit codes:
#   0  every pod has a node, pods of team batch run on dedicated=batch nodes,
#      and every pod is ready
#   1  at least one pod has no node: no node passed the scheduler's Filter
#   2  every pod has a node, but a pod of team batch runs on a node without
#      the label dedicated=batch
#   3  a pod is not ready
set -uo pipefail

cols=NAME:.metadata.name,NODE:.spec.nodeName,TEAM:.metadata.labels.team
cols=$cols,DELETING:.metadata.deletionTimestamp
unscheduled=0
stray=0
notready=0

# tolerated <tolerations> <key> <value> <effect>: succeeds when one of the
# tolerations (lines key|operator|value|effect) matches the taint. An empty
# effect matches every effect; operator Exists ignores the value, and Exists
# with an empty key matches every taint.
tolerated() {
    local tols=$1 key=$2 value=$3 effect=$4 k op v e
    while IFS='|' read -r k op v e; do
        [[ -z $k && -z $op ]] && continue
        [[ -n $e && $e != "$effect" ]] && continue
        if [[ $op == Exists ]]; then
            [[ -z $k || $k == "$key" ]] && return 0
        else
            [[ $k == "$key" && $v == "$value" ]] && return 0
        fi
    done <<< "$tols"
    return 1
}

tol_tpl='{range .spec.tolerations[*]}{.key}|{.operator}|{.value}|{.effect}{"\n"}{end}'
taint_tpl='{range .spec.taints[*]}{.key}|{.value}|{.effect}{"\n"}{end}'

while read -r name node team deleting; do
    [[ -z $name ]] && continue
    # A pod that is being deleted is on its way out; skip it.
    [[ $deleting != "<none>" ]] && continue

    if [[ $node == "<none>" ]]; then
        # The scheduler writes its reason into the PodScheduled condition.
        # Give it a few seconds in case the pod was created just now.
        msg=""
        for _ in $(seq 1 10); do
            msg=$(kubectl get pod "$name" \
                -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].message}')
            [[ -n $msg ]] && break
            sleep 1
        done
        echo "NOT YET  $name has no node"
        if [[ -n $msg ]]; then
            echo "$msg" | sed -E 's/(available:|,|\.) /\1\n/g' | sed 's/^/hint       /'
        else
            echo "hint       the scheduler has not tried this pod yet"
        fi
        unscheduled=1
        continue
    fi

    if [[ $team == batch ]]; then
        have=$(kubectl get node "$node" -o jsonpath='{.metadata.labels.dedicated}')
        if [[ $have != batch ]]; then
            echo "NOT YET  $name runs on $node, not on a node labelled dedicated=batch"
            echo "hint     a toleration lets a pod onto a tainted node, it does not pull it there;"
            echo "hint     add nodeSelector dedicated: batch to the pod template"
            stray=1
            continue
        fi
    fi

    if ! kubectl wait pod/"$name" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
        echo "NOT YET  $name is on $node but not ready"
        echo "hint     read the kubelet events: kubectl describe pod $name"
        notready=1
        continue
    fi

    # NoSchedule taints of the node that this running pod does not tolerate.
    tols=$(kubectl get pod "$name" -o jsonpath="$tol_tpl")
    extra=""
    while IFS='|' read -r key value effect; do
        [[ -z $key || $effect != NoSchedule ]] && continue
        tolerated "$tols" "$key" "$value" "$effect" && continue
        extra="$extra, does not tolerate $key=$value:$effect"
    done < <(kubectl get node "$node" -o jsonpath="$taint_tpl")
    echo "OK       $name on $node$extra"
done < <(kubectl get pods --no-headers -o custom-columns="$cols" | sort)

if (( unscheduled )); then
    # Taints of the worker nodes (the control plane taint is left out).
    while read -r n; do
        t=$(kubectl get node "$n" -o jsonpath="$taint_tpl" \
            | grep -v '^node-role' | sed -E 's/^([^|]*)\|([^|]*)\|(.*)$/\1=\2:\3/' | paste -sd ' ' -)
        [[ -n $t ]] && echo "hint     $n has taints: $t"
    done < <(kubectl get nodes -o name | sed 's|^node/||')
    echo "hint     a pod needs a toleration for every NoSchedule and NoExecute taint"
    echo "hint     of the node; a toleration without effect matches both"
    exit 1
fi
(( stray )) && exit 2
(( notready )) && exit 3
exit 0
