#!/usr/bin/env bash
# Four checks for the k8s-service-types lesson. Calls come from a throwaway
# container on the kind docker network: a machine outside the cluster.
#
#   0  all checks pass
#   1  Service web is not type LoadBalancer      -> negative/clusterip.yaml
#   2  the node running the web pod does not answer on the nodePort
#                                                -> negative/wrong-target-port.yaml
#   3  no external IP in status.loadBalancer, or packets for it routed to a
#      node do not reach the pod                 -> negative/lb-pending.yaml
#   4  externalTrafficPolicy is not Local, or the pod does not see the
#      caller's own address
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
checks=0
IMG=alpine@sha256:49340b346798875b5592e5d420241f2f9cfba5f47e62ebb1446a1b34734e898f

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
command -v docker >/dev/null || bad "docker is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# outside SCRIPT: run a shell script in a fresh container on the kind network.
outside() {
    docker run --rm --network kind --cap-add NET_ADMIN "$IMG" sh -c "$1" 2>/dev/null
}

# 1. Service web is type LoadBalancer.
type=$(kubectl -n "$NS" get service web -o jsonpath='{.spec.type}' 2>/dev/null)
[[ "$type" == LoadBalancer ]] || bad "Service web is '${type:-missing}', not LoadBalancer" 1
port=$(kubectl -n "$NS" get service web -o jsonpath='{.spec.ports[0].nodePort}')
ok "Service web is LoadBalancer with nodePort $port"

# 2. The node that runs the web pod answers on the nodePort from outside.
kubectl -n "$NS" wait pod -l app=web --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "web pod is not Ready" 2
node=$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].spec.nodeName}')
ip=$(kubectl get node "$node" \
    -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
reply=""
deadline=$((SECONDS + WAIT))
while (( SECONDS < deadline )); do
    reply=$(outside "wget -qO- -T 2 http://$ip:$port")
    [[ "$reply" == pod=* ]] && break
    sleep 2
done
[[ "$reply" == pod=* ]] || bad "$node ($ip:$port) does not answer from outside" 2
ok "$node ($ip:$port) answers from outside: $reply"

# 3. An external IP in status.loadBalancer; packets for it, routed to the
#    node, reach the pod.
lbip=$(kubectl -n "$NS" get service web -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
[[ -n "$lbip" ]] || bad "no IP in status.loadBalancer.ingress (EXTERNAL-IP pending)" 3
reply=$(outside "ip route add $lbip/32 via $ip && hostname -i && wget -qO- -T 3 http://$lbip")
[[ "$reply" == *pod=* ]] || bad "external IP $lbip routed via $node does not reach the pod" 3
ok "external IP $lbip routed via $node reaches the pod"

# 4. Local policy: the pod sees the caller's own address.
policy=$(kubectl -n "$NS" get service web -o jsonpath='{.spec.externalTrafficPolicy}')
[[ "$policy" == Local ]] || bad "externalTrafficPolicy is '$policy', not Local" 4
me=$(head -n 1 <<<"$reply")
[[ "$reply" == *"client=$me" ]] || bad "pod saw '$(tail -n 1 <<<"$reply")', caller is $me" 4
ok "externalTrafficPolicy Local: the pod sees the caller $me"

printf 'checks=%d\n' "$checks"
exit 0
