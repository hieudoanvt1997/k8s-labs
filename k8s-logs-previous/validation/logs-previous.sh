#!/usr/bin/env bash
# Checks for the k8s-logs-previous lesson.
#
#   0  all checks pass
#   1  not exactly one Ready pod `api` whose restartCount equals MAX_FAIL of the
#      Deployment (the app restarts forever, e.g. the counter is not in emptyDir)
#   2  `kubectl logs` does not print the line of the current run (e.g. the app
#      writes its log to a file in the container instead of stdout)
#   3  `kubectl logs --previous` does not print the run right before, or still
#      prints something when the container never restarted
#   4  on the node, the log directory of the container does not hold exactly the
#      files of the last two runs (kubelet does not remove stopped containers
#      as by default)
#   9  tool error
#
# Usage: logs-previous.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-180}
# Three restarts with growing back-off, then kubelet removes old containers once
# a minute: the negative timeout (45s) is not enough, and timing out would
# wrongly return code 1.
(( WAIT < 180 )) && WAIT=180
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot connect to the cluster" 9

k get deploy api >/dev/null 2>&1 || bad "deploy/api not found" 1
max=$(k get deploy api -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="MAX_FAIL")].value}')
[[ "$max" =~ ^[0-9]+$ ]] || bad "deploy/api has no numeric env MAX_FAIL" 1

# Wait: exactly one pod, container ready, restartCount equal to MAX_FAIL.
# A container without a readinessProbe is ready the moment it starts, so a
# crash-looping container can show true/$max for a second before it exits
# again: the state must hold on 3 polls in a row.
deadline=$((SECONDS + WAIT)); state=""; streak=0
while (( SECONDS < deadline )); do
    state=$(k get pods -l app=api -o jsonpath='{range .items[*]}{.status.containerStatuses[0].ready}/{.status.containerStatuses[0].restartCount}{"\n"}{end}' 2>/dev/null)
    if [[ "$state" == "true/$max" ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
need="one pod true/$max on 3 polls in a row"
(( streak >= 3 )) \
    || bad "pod api: '$(echo $state)' (ready/restartCount) after ${WAIT}s, need $need" 1
ok "one pod api Ready, container restarted $max times"

pod=$(k get pods -l app=api -o jsonpath='{.items[0].metadata.name}')
cur=$(k logs "$pod" 2>/dev/null)
[[ "$cur" == "run $((max + 1)):"* ]] \
    || bad "kubectl logs printed '${cur:-<empty>}', need the line of run $((max + 1))" 2
ok "kubectl logs prints run $((max + 1))"

prev=$(k logs "$pod" --previous 2>/dev/null); pcode=$?
if (( max == 0 )); then
    (( pcode != 0 )) || bad "container never restarted but --previous still printed '$prev'" 3
    ok "--previous fails when the container never restarted"
else
    [[ $pcode -eq 0 && "$prev" == "run $max:"* ]] \
        || bad "--previous printed '${prev:-<empty>}', need the line of run $max" 3
    ok "--previous prints run $max, nothing further back"
fi

# Below the API: the log directory of the container on the node, read through
# kubelet's /logs/ endpoint. File names are the restartCount of each run.
node=$(k get pod "$pod" -o jsonpath='{.spec.nodeName}')
uid=$(k get pod "$pod" -o jsonpath='{.metadata.uid}')
url="/api/v1/nodes/$node/proxy/logs/pods/${NS}_${pod}_${uid}/app/"
if (( max == 0 )); then want="0.log"; else want="$((max - 1)).log $max.log"; fi
files=""
while :; do
    files=$(kubectl get --raw "$url" 2>/dev/null | sed -n 's/.*>\(.*\)<\/a>/\1/p' | sort -n | tr '\n' ' ' | sed 's/ $//')
    [[ "$files" == "$want" ]] && break
    (( SECONDS < deadline + 90 )) || break
    sleep 3
done
[[ "$files" == "$want" ]] || bad "log files on node $node: '${files:-<unreadable>}', need '$want'" 4
ok "only left on the node: $files"

printf 'checks=%d\n' "$checks"
exit 0
