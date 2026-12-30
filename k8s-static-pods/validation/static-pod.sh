#!/usr/bin/env bash
# Grader for the k8s-static-pods lesson. It checks that pod web runs as a
# static pod: the kubelet of a node runs it from a manifest file, and the pod
# in the API is only the mirror pod that this kubelet created.
#
#   0  the pods with label app=web are one mirror pod web-<node>, owned by
#      that node, ready, label version=v2, and the node runs its container
#   1  there is no pod with label app=web, or it is not ready in time
#   2  a pod app=web has no kubernetes.io/config.mirror annotation: it was
#      created through the API server             -> negative/api-pod.yaml
#   3  a pod app=web is owned by a controller (DaemonSet, ReplicaSet...),
#      not by a node                               -> negative/daemonset.yaml
#   4  the node runs no container for the static pod named by the mirror pod
#   5  the static pod runs an older manifest (label version is not v2)
#   9  tool error
#
# Usage: static-pod.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# name|deleting|owner kind|owner name|mirror hash|node|ready|version
q='{range .items[*]}{.metadata.name}|{.metadata.deletionTimestamp}|'
q+='{.metadata.ownerReferences[0].kind}|{.metadata.ownerReferences[0].name}|'
q+='{.metadata.annotations.kubernetes\.io/config\.mirror}|{.spec.nodeName}|'
q+='{.status.conditions[?(@.type=="Ready")].status}|{.metadata.labels.version}{"\n"}{end}'

mirror="" hash="" node="" owner="" version=""
for _ in $(seq 1 "$WAIT"); do
    mirror="" ready=""
    while IFS='|' read -r pod deleting okind oname h n r v; do
        [[ -z $pod || -n $deleting ]] && continue
        if [[ -n $okind && $okind != Node ]]; then
            bad "pod $pod is owned by $okind/$oname: a controller created it through the API, it is not a static pod" 3
        fi
        if [[ -z $h ]]; then
            bad "pod $pod has no kubernetes.io/config.mirror annotation: it was created through the API, not from a file on a node" 2
        fi
        mirror=$pod hash=$h node=$n owner="$okind/$oname" ready=$r version=$v
    done < <(kubectl -n "$NS" get pods -l app=web -o jsonpath="$q")
    [[ -n $mirror && $ready == True ]] && break
    sleep 1
done

[[ -n $mirror ]] || bad "there is no pod with label app=web" 1
[[ $ready == True ]] || bad "mirror pod $mirror is not ready after ${WAIT}s" 1
[[ $mirror == "web-$node" && $owner == "Node/$node" ]] \
  || bad "mirror pod $mirror is not named web-<node> or not owned by its node ($owner)" 1
ok "pod $mirror is the mirror pod of a static pod on $node (owner $owner)"

running=$(docker exec "$node" crictl ps -q --state running \
            --label "io.kubernetes.pod.uid=$hash" 2>/dev/null)
[[ -n $running ]] || bad "$node runs no container for static pod ${hash:0:13}" 4
ok "$node runs a container for static pod ${hash:0:13}"

[[ $version == v2 ]] || bad "the static pod runs label version=$version, not v2" 5
ok "the static pod runs the v2 manifest"

echo "checks=$checks"
exit 0
