#!/usr/bin/env bash
# Self-check for the Service types lab. Run it in the lab namespace, on the
# machine that runs kind: it calls the nodes from container `outside`, a
# container on the same docker network as the nodes but not part of the cluster.
#
#   validation/check.sh outside   # Service web answers from outside the
#                                 # cluster on the nodePort of every node
#   validation/check.sh lb        # ... and it has an external IP in
#                                 # status.loadBalancer that answers too
#   validation/check.sh local     # externalTrafficPolicy Local: the pod
#                                 # sees the address of the real caller
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits:
# 1 Service web has no nodePort, 2 a node does not answer on the nodePort,
# 3 no external IP, or it does not answer, 4 the pod does not see the
# caller's own address, 5 container outside is not running.
set -uo pipefail
usage="usage: check.sh <outside|lb|local>"
want=${1:?$usage}
case "$want" in
    outside|lb|local) ;;
    *) echo "$usage" >&2; exit 9 ;;
esac

addr='{.status.addresses[?(@.type=="InternalIP")].address}'

# call URL: one HTTP request from container outside, retried for a few
# seconds because kube-proxy needs a moment to follow a Service change.
call() {
    local out=""
    for _ in 1 2 3 4; do
        out=$(docker exec outside wget -qO- -T 2 "$1" 2>/dev/null) && break
        out=""
        sleep 1
    done
    printf '%s' "$out"
}

if [[ "$(docker inspect -f '{{.State.Running}}' outside 2>/dev/null)" != true ]]; then
    echo "NOT YET  container outside is not running"
    echo "hint     start it again with the docker run line of the setup block"
    exit 5
fi
me=$(docker exec outside hostname -i)

# 1. Service web has a nodePort (type NodePort or LoadBalancer).
fmt='{.spec.type} {.spec.ports[0].nodePort} {.spec.externalTrafficPolicy}'
read -r type port policy < <(kubectl get service web -o jsonpath="$fmt" 2>/dev/null; echo)
if [[ -z "${port:-}" ]]; then
    echo "NOT YET  Service web is ${type:-missing}: no nodePort, nothing listens outside"
    echo "hint     kubectl apply -f manifests/web-svc-nodeport.yaml"
    exit 1
fi
echo "OK       Service web is $type with nodePort $port"

if [[ "$want" == local ]]; then
    # 2L. Only nodes that run a web pod take outside traffic, and they keep
    #     the caller's address.
    if [[ "$policy" != Local ]]; then
        echo "NOT YET  externalTrafficPolicy is $policy"
        echo "hint     add externalTrafficPolicy: Local under spec: of the Service, then apply"
        exit 4
    fi
    echo "OK       externalTrafficPolicy is Local"
    node=$(kubectl get pods -l app=web -o jsonpath='{.items[0].spec.nodeName}')
    ip=$(kubectl get node "$node" -o jsonpath="$addr")
    reply=$(call "http://$ip:$port")
    if [[ "$reply" != *"client=$me" ]]; then
        echo "NOT YET  $node ($ip:$port) replied '${reply:-nothing}', expected client=$me"
        echo "hint     kubectl get endpointslice -l kubernetes.io/service-name=web"
        exit 4
    fi
    echo "OK       $node runs the pod and answers: $reply (outside is $me)"
    exit 0
fi

# 2. Every node answers on the nodePort, even a node without a web pod.
for node in $(kubectl get nodes -o name | cut -d/ -f2); do
    ip=$(kubectl get node "$node" -o jsonpath="$addr")
    reply=$(call "http://$ip:$port")
    if [[ -z "$reply" ]]; then
        echo "NOT YET  node $node ($ip:$port) does not answer"
        echo "hint     kubectl get pods -l app=web; kubectl get endpointslice"
        exit 2
    fi
    echo "OK       node $node ($ip:$port) answers: $reply"
done

[[ "$want" == outside ]] && exit 0

# 3. An external IP in status.loadBalancer, and it answers from outside.
lbip=$(kubectl get service web -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [[ -z "$lbip" ]]; then
    echo "NOT YET  no IP in status.loadBalancer.ingress (EXTERNAL-IP <pending>)"
    echo "hint     a load balancer controller writes it; this cluster has none."
    echo "hint     play its part: kubectl patch service web --subresource=status ..."
    exit 3
fi
reply=$(call "http://$lbip")
if [[ -z "$reply" ]]; then
    echo "NOT YET  external IP $lbip does not answer from outside"
    echo "hint     packets for $lbip must reach a node:"
    echo "hint     docker exec outside ip route add $lbip/32 via <node IP>"
    exit 3
fi
echo "OK       external IP $lbip answers: $reply"
