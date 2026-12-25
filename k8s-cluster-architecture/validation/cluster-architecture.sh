#!/usr/bin/env bash
# Grader for the k8s-cluster-architecture lesson, in the end state of the lesson
# (the exercise): kube-scheduler and kube-controller-manager run again, and
# Deployment `web` has three pods, each placed on a node and Ready.
#
#   0  all checks pass
#   1  Deployment web is missing or asks for fewer than 3 pods (exercise not done)
#   2  a pod of web has no node: no scheduler picked it up
#   3  every pod has a node, but not all of them are Ready (the kubelet on the
#      node could not start the container)
#   9  tool error
#
# Usage: cluster-architecture.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: Deployment web asks for at least 3 pods.
want=$(k get deployment web -o jsonpath='{.spec.replicas}' 2>/dev/null)
(( ${want:-0} >= 3 )) || bad "Deployment web asks for ${want:-no} pods, expected 3" 1
ok "Deployment web asks for $want pods"

# 2: there are $want pods of web (not being deleted), and each one has a node.
# The controller creates them and the scheduler fills in spec.nodeName.
tpl='{range .items[*]}{.metadata.name}|{.spec.nodeName}|{.metadata.deletionTimestamp}{"\n"}{end}'
deadline=$((SECONDS + WAIT)); placed=0; total=0
while (( SECONDS < deadline )); do
    placed=0; total=0
    while IFS='|' read -r pod node gone; do
        [[ -n "$pod" && -z "$gone" ]] || continue
        total=$((total+1))
        [[ -n "$node" ]] && placed=$((placed+1))
    done < <(k get pods -l app=web -o jsonpath="$tpl" 2>/dev/null)
    (( total >= want && placed == total )) && break
    sleep 2
done
(( total >= want && placed == total )) \
    || bad "$placed of $total pods of web have a node after ${WAIT}s (want $want)" 2
ok "all $total pods of web have a node"

# 3: the kubelet on each node started the container: $want pods Ready.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(k get deployment web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    (( ${ready:-0} >= want )) && break
    sleep 2
done
(( ${ready:-0} >= want )) || bad "${ready:-0} of $want pods of web are Ready after ${WAIT}s" 3
ok "$ready pods of web are Ready"

printf 'checks=%d\n' "$checks"
exit 0
