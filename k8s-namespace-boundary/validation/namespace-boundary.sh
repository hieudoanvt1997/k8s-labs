#!/usr/bin/env bash
# Five checks for the k8s-namespace-boundary lesson.
#
#   0  all five checks pass
#   1  pod client is not Ready: every later check has to exec into it
#   2  the `search` line in client's /etc/resolv.conf does not start with its
#      namespace: the mechanism tying short names to the namespace is gone
#   3  the short name `api` does not resolve to the ClusterIP of Service `api`
#      in client's namespace: no proof that short names go to the caller's
#      namespace
#   4  the namespace-qualified name `api.team-b` does not resolve
#   5  team-b's NetworkPolicy does not block traffic from another namespace
#   9  tool error
#
# Usage: namespace-boundary.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - client Ready. Read the Ready condition, not the phase: a Running pod whose
# readiness fails is still not usable.
deadline=$((SECONDS + WAIT)); ready=""
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get pod client \
              -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$ready" == "True" ]] && break
    sleep 2
done
[[ "$ready" == "True" ]] || bad "pod client not Ready after ${WAIT}s (Ready=$ready)" 1
ok "pod client Ready"

# 2 - kubelet writes the pod's namespace as the FIRST element of the search
# line. Compare the first element exactly, not just "contains": the order is
# what decides which namespace a short name goes to first.
search=$(kubectl -n "$NS" exec client -- grep '^search' /etc/resolv.conf 2>/dev/null)
first=$(awk '{print $2}' <<<"$search")
[[ "$first" == "$NS.svc.cluster.local" ]] \
  || bad "client's search line starts with '$first', not '$NS.svc.cluster.local'" 2
ok "resolv.conf: search starts with $NS.svc.cluster.local"

# 3 - the short name `api` must resolve to the ClusterIP of Service `api` in
# the SAME namespace as client. Compare addresses, not just "resolves": on a
# node with its own search domain (kubelet appends it after the three
# cluster.local elements), a short name with no match in the cluster can still
# resolve to an address outside the cluster: resolved, wrong target. The lab
# cluster has no node search domain today, but the check does not rely on that.
#
# Ask for IPv4 only (ahostsv4), not `getent hosts`: the Service here is
# IPv4-only, `getent hosts` asks AAAA first, and on a node with its own search
# domain the AAAA query can slip out to an IPv6 address outside the cluster.
local_ip=$(kubectl -n "$NS" get svc api -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
short_ip=$(kubectl -n "$NS" exec client -- getent ahostsv4 api 2>/dev/null | awk '{print $1; exit}')
[[ -n "$local_ip" && "$short_ip" == "$local_ip" ]] \
  || bad "short name api resolves to '${short_ip:-nothing}', ClusterIP of api in $NS is '${local_ip:-none}'" 3
ok "short name api resolves to the ClusterIP of Service api in $NS"

# 4 - a namespace-qualified name must resolve: the boundary belongs to the
# short name, not to DNS.
kubectl -n "$NS" exec client -- getent hosts api.team-b.svc.cluster.local >/dev/null 2>&1 \
  || bad "api.team-b.svc.cluster.local does not resolve from $NS" 4
ok "api.team-b.svc.cluster.local resolves from $NS"

# 5 - once team-b has a NetworkPolicy, traffic from another namespace must be
# blocked. Try a few times: the network plugin applies policies asynchronously.
blocked=0
for _ in 1 2 3 4 5; do
    if ! kubectl -n "$NS" exec client -- curl -s -m 3 -o /dev/null http://api.team-b >/dev/null 2>&1; then
        blocked=1; break
    fi
    sleep 2
done
(( blocked == 1 )) || bad "client in $NS still reaches api.team-b although team-b has a NetworkPolicy" 5
ok "traffic from $NS into team-b is blocked"

printf 'checks=%d\n' "$checks"
exit 0
