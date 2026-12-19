#!/usr/bin/env bash
# Grader for the k8s-actor-chain lab, at the end state of the lab: Deployment
# web has 3 Ready pods, and both broken Deployments have been fixed at the
# right layer (sched-fail got a CPU request a node can hold, pull-fail got an
# image that exists).
#
# The exit code CLASSIFIES the failure:
#   0  all checks pass
#   1  Deployment web does not have 3 Ready pods
#   2  the pod of sched-fail is not Running (the scheduler cannot place it:
#      spec.nodeName stays empty)
#   3  the pod of pull-fail is not Running (placed on a node, but the kubelet
#      cannot start its container)
#   9  tooling error
#
# Usage: actor-chain.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - Deployment web must have 3 Ready pods.
k get deploy/web >/dev/null 2>&1 || bad "deploy/web not found in namespace $NS" 1
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(k get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "3" ]] && break
    sleep 2
done
[[ "$ready" == "3" ]] || bad "only $ready/3 pods of web are Ready after ${WAIT}s" 1
ok "deploy/web has 3 Ready pods"

# running_pod <app>: name and node of the single live pod of <app> once it has
# been Running and Ready on 3 consecutive polls (a container without a
# readinessProbe counts as Ready the instant it starts). Pods being deleted
# are ignored. Prints nothing if that never happens within WAIT seconds.
running_pod() {
    local app=$1 deadline=$((SECONDS + WAIT)) good=0 line live
    while (( SECONDS < deadline )); do
        live=$(k get pods -l app="$app" -o jsonpath='{range .items[*]}{.metadata.name}|{.metadata.deletionTimestamp}|{.spec.nodeName}|{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' 2>/dev/null \
               | awk -F'|' '$1 != "" && $2 == ""')
        line=""
        if [[ $(grep -c . <<<"$live") == 1 ]]; then
            IFS='|' read -r name _ node phase rdy <<<"$live"
            [[ -n "$node" && "$phase" == Running && "$rdy" == True ]] && line="$name $node"
        fi
        if [[ -n "$line" ]]; then
            good=$((good+1))
            (( good >= 3 )) && { echo "$line"; return; }
        else
            good=0
        fi
        sleep 2
    done
}

# 2 - sched-fail: the scheduler must have placed its pod and it must run.
read -r pod node <<<"$(running_pod sched-fail)"
if [[ -z "${pod:-}" ]]; then
    why=$(k get pods -l app=sched-fail \
          -o jsonpath='{.items[0].status.conditions[?(@.type=="PodScheduled")].message}' 2>/dev/null)
    bad "pod of sched-fail is not Running after ${WAIT}s (${why:-no scheduling message})" 2
fi
ok "pod $pod of sched-fail is Running on $node"

# 3 - pull-fail: placed on a node AND its container started by the kubelet.
pod=""; node=""
read -r pod node <<<"$(running_pod pull-fail)"
if [[ -z "${pod:-}" ]]; then
    why=$(k get pods -l app=pull-fail \
          -o jsonpath='{.items[0].status.containerStatuses[0].state.waiting.reason}' 2>/dev/null)
    bad "pod of pull-fail is not Running after ${WAIT}s (${why:-no waiting reason})" 3
fi
ok "pod $pod of pull-fail is Running on $node"

printf 'checks=%d\n' "$checks"
exit 0
