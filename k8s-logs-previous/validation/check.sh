#!/usr/bin/env bash
# Self-check for the logs-previous lab: Deployment api fails its first
# MAX_FAIL runs, then keeps running. What can kubectl logs still read, and
# which log files does kubelet keep on the node?
#
#   validation/check.sh 3     # right after the lab is set up (MAX_FAIL=3)
#   validation/check.sh 0     # after kubectl set env deploy/api MAX_FAIL=0
#
# Five checks: MAX_FAIL in the Deployment, one Ready pod that restarted
# MAX_FAIL times, kubectl logs (the current run), kubectl logs --previous (the
# run before it), the log files of container app on the node. Prints one OK or
# NOT YET line per check, a hint under each NOT YET, and exits non-zero until
# all pass: 1 Deployment, 2 pod, 3 kubectl logs, 4 files on the node.
set -uo pipefail
usage="usage: check.sh <failed-runs> [namespace]"
want=${1:?$usage}
[[ "$want" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 9; }
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }
env_path='{.spec.template.spec.containers[0].env[?(@.name=="MAX_FAIL")].value}'

max=$(k get deploy api -o jsonpath="$env_path" 2>/dev/null)
if [[ "$max" != "$want" ]]; then
    echo "NOT YET  Deployment api sets MAX_FAIL=${max:-<none>}, expected $want"
    echo "hint     kubectl set env deploy/api MAX_FAIL=$want"
    exit 1
fi
echo "OK       Deployment api sets MAX_FAIL=$want"

# One pod, created from the current template, Ready, restarted MAX_FAIL times.
# Pods being deleted (an old pod lingers for its grace period after a rollout)
# and pods of another template are ignored.
pods='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
pods+='{.spec.containers[0].env[?(@.name=="MAX_FAIL")].value}/'
pods+='{.status.containerStatuses[0].ready}/{.status.containerStatuses[0].restartCount}{"\n"}{end}'
# A container without a readinessProbe is ready the moment it starts, even if
# it crashes a second later: the pod must look the same on 3 polls in a row.
cur=""; streak=0
for _ in $(seq 15); do
    cur=$(k get pods -l app=api -o jsonpath="$pods" 2>/dev/null | awk -F/ -v w="$want" '$2 == "" && $3 == w')
    if [[ $(grep -c . <<<"$cur") == 1 && "$cur" == */true/"$want" ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
if (( streak < 3 )); then
    echo "NOT YET  no single Ready pod of api that restarted $want times yet"
    echo "hint     kubelet waits longer before each restart; wait for the rollout:"
    echo "hint     kubectl rollout status deploy/api --timeout=180s"
    exit 2
fi
echo "OK       one pod api is Ready after $want restarts (run $((want + 1)) is running)"
pod=${cur%%/*}

fail=0
cur=$(k logs "$pod" 2>/dev/null | tail -n 1)
if [[ "$cur" == "run $((want + 1)):"* ]]; then
    echo "OK       kubectl logs prints the current run: $cur"
else
    echo "NOT YET  kubectl logs prints '${cur:-<nothing>}', expected run $((want + 1))"
    echo "hint     kubectl logs only shows what the app writes to stdout and stderr"
    fail=3
fi

prev=$(k logs "$pod" --previous 2>/dev/null); pcode=$?
if (( want == 0 )); then
    if (( pcode != 0 )); then
        echo "OK       kubectl logs --previous has no run to read: the container never restarted"
    else
        echo "NOT YET  kubectl logs --previous prints '$prev' in a pod that never restarted"
        echo "hint     kubectl get pods -l app=api"
        fail=3
    fi
elif (( pcode == 0 )) && [[ "$prev" == "run $want:"* ]]; then
    echo "OK       kubectl logs --previous prints the run before it: $prev"
else
    echo "NOT YET  kubectl logs --previous prints '${prev:-<nothing>}', expected run $want"
    echo "hint     --previous reads the container in lastState.terminated of the pod"
    fail=3
fi

# The log directory of container app on the node, read through kubelet's
# /logs/ endpoint. File names are the restartCount of each run. kubelet removes
# stopped containers and their log files once a minute: retry up to 90s.
node=$(k get pod "$pod" -o jsonpath='{.spec.nodeName}')
dir=$(k get pod "$pod" -o jsonpath='{.metadata.namespace}_{.metadata.name}_{.metadata.uid}')
url="/api/v1/nodes/$node/proxy/logs/pods/$dir/app/"
if (( want == 0 )); then
    expect="0.log"; runs="run 1"
else
    expect="$((want - 1)).log $want.log"; runs="runs $want and $((want + 1))"
fi
files=""
for _ in $(seq 30); do
    files=$(kubectl get --raw "$url" 2>/dev/null | sed -n 's/.*>\(.*\)<\/a>/\1/p' \
            | sort -n | tr '\n' ' ' | sed 's/ $//')
    [[ "$files" == "$expect" ]] && break
    sleep 3
done
if [[ "$files" == "$expect" ]]; then
    echo "OK       log files of container app on the node: $files ($runs)"
else
    echo "NOT YET  log files of container app on the node: ${files:-<none>}, expected $expect"
    echo "hint     kubelet removes stopped containers once a minute: wait, run again"
    fail=4
fi

exit "$fail"
