#!/usr/bin/env bash
# Where the two volumes of Deployment web live on the node that holds PVC data:
#   - the emptyDir is a directory under the pod's UID in kubelet's pod directory
#     (/var/lib/kubelet/pods/<pod UID>/volumes/kubernetes.io~empty-dir/<name>);
#   - the PV of the local-path provisioner is a directory named after the PV,
#     the namespace and the PVC (/var/local-path-provisioner/<pv>_<ns>_<pvc>).
# On kind every node is a Docker container, so `docker exec` reads its disk.
#
#   bash validation/node-dirs.sh
set -uo pipefail
node=$(bash "$(dirname "$0")/data-node.sh") || exit 1
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,UID:.metadata.uid
echo "on node $node:"
docker exec "$node" sh -c 'ls -d /var/lib/kubelet/pods/*/volumes/kubernetes.io~empty-dir/cache \
    /var/local-path-provisioner/* 2>/dev/null' | sed 's/^/  /'
