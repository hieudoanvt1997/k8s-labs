#!/usr/bin/env bash
# Lab helper: wait until kubelet's figures for one node are fresh.
#
# Right after kubelet evicts a pod, the memory figures it reads (Summary API)
# can still include the memory of that pod for a few seconds. A threshold
# computed from those figures would be too low. This script waits until
#   1. the node memory sample in the Summary API was taken after the script
#      started (so it no longer counts a pod stopped before that), and
#   2. every Running pod on the node has a memory working set,
# then prints memory.available from that fresh sample.
#
# Usage: wait-node-stats.sh <node>
set -euo pipefail
node=${1:?usage: wait-node-stats.sh <node>}
start=$(date -u +%s)

avail=""; t=0; have=0; want=0
for _ in $(seq 120); do
    summary=$(kubectl get --raw "/api/v1/nodes/$node/proxy/stats/summary" 2>/dev/null) || summary=""
    if [[ -n "$summary" ]]; then
        t=$(jq '.node.memory.time | sub("\\.[0-9]+"; "") | fromdateiso8601' <<<"$summary")
        avail=$(jq '.node.memory.availableBytes / 1048576 | floor' <<<"$summary")
        have=$(jq '[.pods[]? | select(.memory.workingSetBytes != null
                     or ([.containers[]?.memory.workingSetBytes // empty] | length > 0))]
                   | length' <<<"$summary")
        want=$(kubectl get pods -A --field-selector "spec.nodeName=$node,status.phase=Running" \
               -o name | wc -l)
        if (( t > start && have >= want )); then
            echo "fresh sample on $node: memory.available ${avail}Mi"
            echo "kubelet has memory stats for $have of $want running pods"
            exit 0
        fi
    fi
    sleep 1
done
echo "timed out: last sample $(( start - t ))s old, stats for $have of $want pods" >&2
exit 1
