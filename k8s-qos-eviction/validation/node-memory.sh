#!/usr/bin/env bash
# Lab helper: print memory on one node the way kubelet sees it.
#
# Numbers come from the kubelet Summary API (the same stats the kubelet
# eviction manager reads) and from the kubelet's live config (configz):
#   - memory.available of the node, and the hard eviction threshold for it;
#   - for each Running pod of the current namespace on that node: its QoS
#     class, its memory request, its working set, and working set - request.
# Needs kubectl and jq.
#
# Usage: node-memory.sh <node>
set -euo pipefail
node=${1:?usage: node-memory.sh <node>}

summary=$(kubectl get --raw "/api/v1/nodes/$node/proxy/stats/summary")
threshold=$(kubectl get --raw "/api/v1/nodes/$node/proxy/configz" \
            | jq -r '.kubeletconfig.evictionHard["memory.available"] // "not set"')
avail=$(jq '.node.memory.availableBytes / 1048576 | floor' <<<"$summary")
echo "node $node: memory.available ${avail}Mi, eviction threshold ${threshold}"

kubectl get pods --field-selector "spec.nodeName=$node,status.phase=Running" -o json \
| jq -r --argjson s "$summary" '
    # quantity string -> MiB (only the suffixes this lab uses)
    def mib: if . == null then 0
             elif test("Mi$") then (.[:-2] | tonumber)
             elif test("Gi$") then (.[:-2] | tonumber * 1024)
             elif test("Ki$") then (.[:-2] | tonumber / 1024)
             else (tonumber / 1048576) end;
    ["POD", "QOS", "REQUEST", "WORKING_SET", "OVER_REQUEST"],
    (.items[] as $p
     | ($s.pods[] | select(.podRef.name == $p.metadata.name
                           and .podRef.namespace == $p.metadata.namespace)) as $st
     | ([$p.spec.containers[].resources.requests.memory | mib] | add | floor) as $req
     | (($st.memory.workingSetBytes
         // ([$st.containers[].memory.workingSetBytes] | add)) / 1048576 | floor) as $ws
     | [$p.metadata.name, $p.status.qosClass, "\($req)Mi", "\($ws)Mi", "\($ws - $req)Mi"])
    | @tsv' \
| awk -F'\t' '{ printf "%-8s %-11s %-8s %-12s %s\n", $1, $2, $3, $4, $5 }'
