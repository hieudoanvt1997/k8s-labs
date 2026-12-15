#!/usr/bin/env bash
# Grader for the k8s-request-limit lab, at the end state of the lab: Deployment
# api requests 100m CPU and is limited to 200m, pod cache has a memory limit
# big enough for the 100 MiB it loads.
#
#   0  all checks pass
#   1  Deployment api has no Ready pod (requests.cpu larger than the free room
#      on every node: the scheduler leaves the pod Pending)
#   2  the api container's cgroup has no 200m CPU quota (cpu.max is not
#      "20000 100000", e.g. no CPU limit at all)
#   3  pod cache did not load its data (OOMKilled: limits.memory too small)
#   9  tooling error
#
# Usage: request-limit.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - the scheduler must have placed the api pod, and it must be Ready.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(k get deploy/api -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    (( ready >= 1 )) && break
    sleep 2
done
if (( ready < 1 )); then
    why=$(k get pods -l app=api \
          -o jsonpath='{.items[0].status.conditions[?(@.type=="PodScheduled")].message}' 2>/dev/null)
    bad "Deployment api has no Ready pod after ${WAIT}s (${why:-no scheduling message})" 1
fi
ok "Deployment api has $ready Ready pod"

# 2 - the CPU limit must reach the kernel: 200m = 20000us in every 100000us.
quota=""
for _ in $(seq 10); do
    quota=$(k exec deployment/api -- cat /sys/fs/cgroup/cpu.max 2>/dev/null)
    [[ "$quota" == "20000 100000" ]] && break
    sleep 2
done
[[ "$quota" == "20000 100000" ]] || bad "cpu.max of the api container is '${quota:-unreadable}', expected '20000 100000' (limits.cpu=200m)" 2
ok "cpu.max of the api container is '$quota'"

# 3 - pod cache must load its 100 MiB without being OOMKilled.
deadline=$((SECONDS + WAIT)); reason=""; loaded=""
while (( SECONDS < deadline )); do
    reason=$(k get pod cache -o jsonpath='{.status.containerStatuses[0].state.terminated.reason}' 2>/dev/null)
    [[ -n "$reason" ]] && break
    loaded=$(k logs cache 2>/dev/null | grep -c '^loaded')
    (( loaded > 0 )) && break
    sleep 2
done
[[ -z "$reason" ]] || bad "pod cache stopped with reason $reason (limits.memory too small for what it loads)" 3
(( loaded > 0 )) || bad "pod cache did not finish loading within ${WAIT}s" 3
ok "pod cache loaded its data and is still running"

printf 'checks=%d\n' "$checks"
exit 0
