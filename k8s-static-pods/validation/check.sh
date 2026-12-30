#!/usr/bin/env bash
# Self-check for the static pod lab. Run it in the lab namespace.
#
#   bash validation/check.sh [running|stopped|v2]
#
#   running  (default) pod web-lab-worker is the mirror pod of a static pod,
#            and lab-worker runs its container
#   stopped  the kubelet on lab-worker no longer runs static pod web
#   v2       static pod web runs again, from the v2 manifest
#
# Every check prints OK or NOT YET, followed by hint lines.
# Exit codes: 0 all OK, 1 not running yet, 2 not stopped yet, 3 not on v2 yet.
set -uo pipefail

state=${1:-running}
node=lab-worker
mirror=web-$node
dir=/etc/kubernetes/manifests

# info: mirror hash|owner kind|ready|version label of pod web-lab-worker
q='{.metadata.annotations.kubernetes\.io/config\.mirror}|'
q+='{.metadata.ownerReferences[0].kind}|'
q+='{.status.conditions[?(@.type=="Ready")].status}|{.metadata.labels.version}'
info() { kubectl get pod "$mirror" -o jsonpath="$q" 2>/dev/null; }

# running_on_node <hash>: ID of the running container of that static pod
running_on_node() {
    docker exec "$node" crictl ps -q --state running \
      --label "io.kubernetes.pod.uid=$1" 2>/dev/null
}

# files: what the kubelet reads in its staticPodPath (no name starting with a dot)
files() { docker exec "$node" sh -c "cd $dir && ls -A | grep -v '^\\.'" 2>/dev/null; }

hash="" owner="" ready="" version=""
read_info() { IFS='|' read -r hash owner ready version < <(info); }

case $state in
running)
    # The kubelet needs a few seconds after the file appears.
    for _ in $(seq 1 15); do
        read_info
        [[ -n $hash && $ready == True ]] && break
        sleep 1
    done
    if [[ -z $hash ]]; then
        echo "NOT YET  there is no mirror pod $mirror"
        echo "hint     the kubelet on $node runs static pods from files in $dir"
        echo "hint     copy manifests/web.yaml there with docker cp"
        exit 1
    fi
    if [[ $ready != True ]]; then
        echo "NOT YET  mirror pod $mirror exists but is not ready yet"
        echo "hint     wait a few seconds and run this script again"
        exit 1
    fi
    echo "OK       $mirror is the mirror pod of static pod ${hash:0:13} (owner $owner)"
    c=$(running_on_node "$hash")
    if [[ -z $c ]]; then
        echo "NOT YET  $node runs no container for static pod ${hash:0:13}"
        exit 1
    fi
    echo "OK       $node runs container ${c:0:13} for static pod ${hash:0:13}"
    ;;
stopped)
    for _ in $(seq 1 15); do
        read_info
        [[ -z $hash ]] && break
        sleep 1
    done
    if [[ -n $hash ]]; then
        echo "NOT YET  $mirror is still there: the kubelet runs static pod ${hash:0:13}"
        echo "hint     the kubelet reads every file in $dir"
        echo "         whose name does not start with a dot. Files there now:"
        files | sed 's/^/           /'
        echo "hint     move the file out of $dir to stop the static pod"
        exit 2
    fi
    echo "OK       there is no mirror pod $mirror"
    left=$(docker exec "$node" crictl ps -q --state running \
             --label io.kubernetes.pod.name="$mirror" 2>/dev/null)
    if [[ -n $left ]]; then
        echo "NOT YET  $node still runs a container of $mirror"
        echo "hint     wait a few seconds and run this script again"
        exit 2
    fi
    echo "OK       $node runs no container of $mirror"
    ;;
v2)
    if kubectl get pod web >/dev/null 2>&1; then
        echo "NOT YET  pod web was created through the API server: it is not a static pod"
        echo "hint     delete pod web; the kubelet only runs a static pod from a file in"
        echo "         $dir on $node"
        exit 3
    fi
    for _ in $(seq 1 15); do
        read_info
        [[ -n $hash && $ready == True && $version == v2 ]] && break
        sleep 1
    done
    if [[ -z $hash ]]; then
        echo "NOT YET  there is no mirror pod $mirror"
        echo "hint     put manifests/web-v2.yaml in $dir on $node"
        exit 3
    fi
    if [[ $version != v2 ]]; then
        echo "NOT YET  static pod ${hash:0:13} runs label version=$version"
        echo "hint     the kubelet runs what the file on $node says: replace that file"
        exit 3
    fi
    if [[ $ready != True ]]; then
        echo "NOT YET  mirror pod $mirror exists but is not ready yet"
        echo "hint     wait a few seconds and run this script again"
        exit 3
    fi
    echo "OK       $mirror is the mirror pod of static pod ${hash:0:13}, version=v2"
    c=$(running_on_node "$hash")
    if [[ -z $c ]]; then
        echo "NOT YET  $node runs no container for static pod ${hash:0:13}"
        exit 3
    fi
    echo "OK       $node runs container ${c:0:13} for static pod ${hash:0:13}"
    ;;
*)
    echo "usage: bash validation/check.sh [running|stopped|v2]" >&2
    exit 9
    ;;
esac
exit 0
