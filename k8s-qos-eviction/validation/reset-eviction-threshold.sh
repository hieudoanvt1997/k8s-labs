#!/usr/bin/env bash
# Lab helper for kind: undo set-eviction-threshold.sh on one node.
#
# The lab raises the memory threshold of kubelet close to the free memory of
# the node, so that one pod using 800 MiB is enough to cross it. Once kubelet
# has evicted that pod, the threshold has to go back: kubelet checks again
# every ~10 seconds, and the memory figures it reads can still include the
# memory of the pod it just stopped, so it could evict a second pod.
#
# This script removes memory.available from evictionHard in the kubelet config
# file inside the node container, restarts kubelet and waits until kubelet no
# longer serves a memory threshold. A kind node has no memory threshold by
# default.
#
# Usage: reset-eviction-threshold.sh <node>
set -euo pipefail
node=${1:?usage: reset-eviction-threshold.sh <node>}
cfg=/var/lib/kubelet/config.yaml

docker exec "$node" sed -i -e '/^  memory\.available:/d' "$cfg"
docker exec "$node" systemctl restart kubelet

got="x"
for _ in $(seq 90); do
    got=$(kubectl get --raw "/api/v1/nodes/$node/proxy/configz" 2>/dev/null \
          | jq -r '.kubeletconfig.evictionHard["memory.available"] // "none"' 2>/dev/null) || got="x"
    [[ "$got" == none ]] && break
    sleep 1
done
if [[ "$got" != none ]]; then
    echo "kubelet on $node still serves a memory threshold (got '$got')" >&2
    exit 1
fi
echo "kubelet on $node: no memory.available threshold, back to the kind default"
