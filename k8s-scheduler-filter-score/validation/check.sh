#!/usr/bin/env bash
# Self-check for the scheduler lab. Run it in the lab namespace.
#
#   bash validation/check.sh
#
# Lists every pod of the namespace with the node the scheduler bound it to:
#   OK       <pod> on <node>
#   NOT YET  <pod> has no node     followed by the scheduler's reason as hint lines
#   NOT YET  <pod> is not ready    the pod has a node, its containers are not up yet
# Exit codes:
#   0  every pod has a node and is ready
#   1  at least one pod has no node: no node passed the scheduler's Filter
#   2  every pod has a node, but at least one is not ready
set -uo pipefail

cols=NAME:.metadata.name,NODE:.spec.nodeName,DELETING:.metadata.deletionTimestamp
unscheduled=0
notready=0

while read -r name node deleting; do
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

    if ! kubectl wait pod/"$name" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
        echo "NOT YET  $name is on $node but not ready"
        echo "hint     the scheduler is done with it; read the kubelet events:"
        echo "hint     kubectl describe pod $name"
        notready=1
        continue
    fi
    echo "OK       $name on $node"
done < <(kubectl get pods --no-headers -o custom-columns="$cols" | sort)

if (( unscheduled )); then
    echo "hint     the scheduler retries on its own when the cluster changes;"
    echo "hint     change what the reason names (requests, ports, taints), not the pod name"
    exit 1
fi
(( notready )) && exit 2
exit 0
