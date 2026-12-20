#!/usr/bin/env bash
# Lab helper for kind: bring one node close to its memory eviction threshold
# without filling the whole machine.
#
# kubelet evicts pods when memory.available of the node drops below the hard
# threshold evictionHard["memory.available"] in its config file. This script
#   1. reads memory.available as kubelet sees it now (Summary API),
#   2. writes threshold = available - <headroom> into the kubelet config file
#      inside the node container (/var/lib/kubelet/config.yaml),
#   3. restarts kubelet and waits until kubelet serves the new value (configz).
# After that, any pod that starts using more than <headroom> MiB pushes the
# node under the threshold. On a real cluster the threshold is set once, in
# the kubelet config of every node, and is much lower.
#
# Usage: set-eviction-threshold.sh <node> <headroom-MiB>
set -euo pipefail
node=${1:?usage: set-eviction-threshold.sh <node> <headroom-MiB>}
headroom=${2:?usage: set-eviction-threshold.sh <node> <headroom-MiB>}
cfg=/var/lib/kubelet/config.yaml

avail=$(kubectl get --raw "/api/v1/nodes/$node/proxy/stats/summary" \
        | jq '.node.memory.availableBytes / 1048576 | floor')
threshold=$((avail - headroom))

# Drop any memory.available line, then add ours right under evictionHard:.
docker exec "$node" sed -i -e '/^  memory\.available:/d' \
    -e "s/^evictionHard:\$/evictionHard:\n  memory.available: ${threshold}Mi/" "$cfg"
if ! docker exec "$node" grep -q '^evictionHard:' "$cfg"; then
    docker exec "$node" sh -c \
        "printf 'evictionHard:\n  memory.available: ${threshold}Mi\n' >> $cfg"
fi
docker exec "$node" systemctl restart kubelet

got=""
for _ in $(seq 90); do
    got=$(kubectl get --raw "/api/v1/nodes/$node/proxy/configz" 2>/dev/null \
          | jq -r '.kubeletconfig.evictionHard["memory.available"] // empty' 2>/dev/null) || true
    [[ "$got" == "${threshold}Mi" ]] && break
    sleep 1
done
if [[ "$got" != "${threshold}Mi" ]]; then
    echo "kubelet on $node does not serve the new threshold (got '${got:-nothing}')" >&2
    exit 1
fi

# After a restart kubelet needs fresh stats for every pod on the node: a pod
# with no stats is put first in line for eviction. Wait until each Running pod
# on the node has a memory working set in the Summary API.
want=$(kubectl get pods -A --field-selector "spec.nodeName=$node,status.phase=Running" \
       -o name | wc -l)
have=0
for _ in $(seq 60); do
    have=$(kubectl get --raw "/api/v1/nodes/$node/proxy/stats/summary" 2>/dev/null \
           | jq '[.pods[]? | select(.memory.workingSetBytes != null
                     or ([.containers[]?.memory.workingSetBytes // empty] | length > 0))]
                 | length' 2>/dev/null) || true
    (( ${have:-0} >= want )) && break
    sleep 1
done
(( ${have:-0} >= want )) || { echo "kubelet has stats for $have of $want pods" >&2; exit 1; }
echo "memory.available on $node before: ${avail}Mi"
echo "kubelet on $node now evicts below: ${threshold}Mi"
