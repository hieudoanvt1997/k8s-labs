#!/usr/bin/env bash
# Grader for the k8s-qos-eviction lab, at the end state of the lab: the node
# came under memory pressure and kubelet evicted pod hungry first; in the
# second round (pod filler) it evicted idle, and steady (under its request)
# is still running.
#
#   0  all checks pass
#   1  pod steady is not in the Guaranteed QoS class (requests and limits are
#      not equal for both cpu and memory)
#   2  pod steady is gone while idle still runs (the pod under its request was
#      lost before the pod over its request)
#   3  pod hungry was not evicted by kubelet for memory (it is still running,
#      or it stopped for another reason)
#   4  second round: pod idle was not evicted for memory after hungry, or pod
#      steady is no longer running
#   9  tooling error
#
# Usage: qos-eviction.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - steady must be Guaranteed: that class is computed when the pod is created.
deadline=$((SECONDS + WAIT)); class=""
while (( SECONDS < deadline )); do
    class=$(k get pod steady -o jsonpath='{.status.qosClass}' 2>/dev/null)
    [[ -n "$class" ]] && break
    sleep 2
done
[[ "$class" == Guaranteed ]] || bad "pod steady is in QoS class '${class:-none}', not Guaranteed" 1
ok "pod steady is in QoS class Guaranteed"

# 2 - kubelet ranks pods over their request first. It may evict more than one
# pod in a row (it re-checks right after cleanup, before its memory figures
# catch up), but steady, which stays under its request, must never go while
# idle, which is over its request, still runs.
# Watch for a while: a violation can appear a few seconds after the pods start.
deadline=$((SECONDS + 30)); ps=""; pi=""
while (( SECONDS < deadline )); do
    ps=$(k get pod steady -o jsonpath='{.status.phase}' 2>/dev/null)
    pi=$(k get pod idle -o jsonpath='{.status.phase}' 2>/dev/null)
    if [[ -n "$ps" && "$ps" != Running && "$ps" != Pending && "$pi" == Running ]]; then
        bad "pod steady is '$ps' while idle is still Running" 2
    fi
    sleep 2
done
ok "pod steady is not lost before idle (steady ${ps:-missing}, idle ${pi:-missing})"

# 3 - hungry must have been evicted by kubelet because of memory.
deadline=$((SECONDS + WAIT)); reason=""; msg=""
while (( SECONDS < deadline )); do
    reason=$(k get pod hungry -o jsonpath='{.status.reason}' 2>/dev/null)
    msg=$(k get pod hungry -o jsonpath='{.status.message}' 2>/dev/null)
    [[ "$reason" == Evicted ]] && break
    sleep 2
done
[[ "$reason" == Evicted ]] || bad "pod hungry has reason '${reason:-none}', not Evicted" 3
[[ "$msg" == *"low on resource: memory"* ]] || bad "pod hungry was evicted, but not for memory: $msg" 3
ok "pod hungry was evicted: low on resource: memory"

src=$(k get events --field-selector involvedObject.name=hungry,reason=Evicted \
        -o jsonpath='{.items[0].reportingComponent} {.items[0].source.component}' 2>/dev/null)
[[ "$src" == *kubelet* ]] || bad "no Evicted event from kubelet for pod hungry (source '${src:-none}')" 3
ok "the Evicted event of hungry comes from kubelet"

# 4 - second round: idle (over its request) evicted after hungry, steady
# (under its request) still running.
# The phase of an evicted idle may be Succeeded (nginx exits 0 when stopped):
# check kubelet's Evicted event, not the phase.
deadline=$((SECONDS + WAIT)); msg=""
while (( SECONDS < deadline )); do
    msg=$(k get events --field-selector involvedObject.name=idle,reason=Evicted \
          -o jsonpath='{.items[0].message}' 2>/dev/null)
    [[ -n "$msg" ]] && break
    sleep 2
done
[[ "$msg" == *"low on resource: memory"* ]] \
    || bad "pod idle was not evicted for memory (event: '${msg:-none}')" 4
ev=$(k get events --field-selector reason=Evicted \
       -o jsonpath='{range .items[*]}{.firstTimestamp} {.involvedObject.name}{"\n"}{end}' 2>/dev/null)
th=$(awk '$2 == "hungry" { print $1; exit }' <<<"$ev")
ti=$(awk '$2 == "idle" { print $1; exit }' <<<"$ev")
[[ -n "$th" && -n "$ti" && ! "$ti" < "$th" ]] || bad "idle was evicted before hungry (hungry ${th:-none}, idle ${ti:-none})" 4
ok "pod idle was evicted for memory, after hungry"
ps=$(k get pod steady -o jsonpath='{.status.phase}' 2>/dev/null)
[[ "$ps" == Running ]] || bad "pod steady is '${ps:-missing}', expected Running" 4
ok "pod steady, under its request, is still Running"

printf 'checks=%d\n' "$checks"
exit 0
