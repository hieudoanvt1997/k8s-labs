#!/usr/bin/env bash
# Self-check for the node affinity lab. Run it in the lab namespace.
#
#   bash validation/check.sh
#
# Lists every pod of the namespace with the node it runs on:
#   OK       <pod> on <node>
#   NOT YET  <pod> has no node             followed by the scheduler's reason
#   NOT YET  <pod> on <node>, which no longer has <key>=<value>
#                                          the pod's nodeSelector does not match
#                                          its node any more
#   NOT YET  <pod> was rejected / is not ready
# Exit codes:
#   0  every pod has a node that matches its nodeSelector, and is ready
#   1  at least one pod has no node: no node passed the scheduler's Filter
#   2  every pod has a node, but at least one runs on a node that no longer
#      carries the labels of its nodeSelector
#   3  a pod was rejected by the kubelet, or is not ready
set -uo pipefail

cols=NAME:.metadata.name,NODE:.spec.nodeName,PHASE:.status.phase
cols=$cols,DELETING:.metadata.deletionTimestamp
unscheduled=0
drift=0
notready=0

while read -r name node phase deleting; do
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

    if [[ $phase == Failed ]]; then
        reason=$(kubectl get pod "$name" -o jsonpath='{.status.reason}')
        echo "NOT YET  $name was rejected on $node: $reason"
        echo "hint     $(kubectl get pod "$name" -o jsonpath='{.status.message}')"
        notready=1
        continue
    fi

    # Compare the pod's nodeSelector with the labels its node has now.
    # The scheduler compared them once, when it placed the pod.
    tpl='{{range $k, $v := .spec.nodeSelector}}{{$k}} {{$v}}{{"\n"}}{{end}}'
    gone=""
    while read -r key want; do
        [[ -z $key ]] && continue
        have=$(kubectl get node "$node" -o go-template="{{index .metadata.labels \"$key\"}}")
        [[ $have == "$want" ]] || gone="$key=$want"
    done < <(kubectl get pod "$name" -o go-template="$tpl")
    if [[ -n $gone ]]; then
        echo "NOT YET  $name on $node, which no longer has $gone"
        echo "hint     a label change does not move a running pod;"
        echo "hint     recreate it (kubectl rollout restart) to place it again"
        drift=1
        continue
    fi

    if ! kubectl wait pod/"$name" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
        echo "NOT YET  $name is on $node but not ready"
        echo "hint     read the kubelet events: kubectl describe pod $name"
        notready=1
        continue
    fi
    echo "OK       $name on $node"
done < <(kubectl get pods --no-headers -o custom-columns="$cols" | sort)

if (( unscheduled )); then
    echo "hint     the scheduler retries on its own when a node gets a matching label;"
    echo "hint     change the labels of a node, or the rule of the pod"
    exit 1
fi
(( drift )) && exit 2
(( notready )) && exit 3
exit 0
