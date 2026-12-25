#!/usr/bin/env bash
# Grader for the k8s-why-orchestration lesson, in the end state of the lesson
# (the exercise): the app that ran as the bare pod `solo` now runs from a
# Deployment, so a controller re-creates its pod on a live node when a node dies.
#
#   0  all checks pass
#   1  there is no Deployment solo (a bare pod is never re-created elsewhere)
#   2  Deployment solo asks for fewer than one pod
#   3  no Ready pod of Deployment solo runs on a Ready node
#   9  tool error
#
# Usage: solo-deployment.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: Deployment solo exists.
k get deployment solo >/dev/null 2>&1 || bad "no Deployment solo in namespace $NS" 1
ok "Deployment solo exists"

# 2: it asks for at least one pod.
want=$(k get deployment solo -o jsonpath='{.spec.replicas}')
(( ${want:-0} >= 1 )) || bad "Deployment solo has replicas=${want:-0}, expected at least 1" 2
ok "Deployment solo asks for $want pod(s)"

# 3: a Ready pod owned (through a ReplicaSet) by Deployment solo, not being
#    deleted, runs on a node whose Ready condition is True.
deadline=$((SECONDS + WAIT)); found=""
tpl='{range .items[*]}{.metadata.name}|{.metadata.ownerReferences[*].name}|'
tpl+='{.spec.nodeName}|{.metadata.deletionTimestamp}{"\n"}{end}'
while (( SECONDS < deadline )) && [[ -z "$found" ]]; do
    while IFS='|' read -r pod rs node gone; do
        [[ -n "$pod" && -n "$rs" && -n "$node" && -z "$gone" ]] || continue
        owner=$(k get replicaset "$rs" \
            -o jsonpath='{.metadata.ownerReferences[?(@.kind=="Deployment")].name}' 2>/dev/null)
        [[ "$owner" == solo ]] || continue
        r=$(k get pod "$pod" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
        n=$(kubectl get node "$node" \
            -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        if [[ "$r" == True && "$n" == True ]]; then found="$pod on $node"; break; fi
    done < <(k get pods -l app=solo -o jsonpath="$tpl" 2>/dev/null)
    [[ -n "$found" ]] || sleep 2
done
[[ -n "$found" ]] || bad "no Ready pod of Deployment solo on a Ready node after ${WAIT}s" 3
ok "pod $found is Ready"

printf 'checks=%d\n' "$checks"
exit 0
