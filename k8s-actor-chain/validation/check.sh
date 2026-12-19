#!/usr/bin/env bash
# Self-check for the actor-chain lab. Run it in the lab namespace.
#
#   validation/check.sh sched-fail   # the pod of sched-fail is placed and Running
#   validation/check.sh pull-fail    # the pod of pull-fail is placed and Running
#
# A pod has to pass two layers: the scheduler places it on a node
# (spec.nodeName is set), then the kubelet on that node starts its container.
# The script prints one OK line per layer passed, or NOT YET with a hint for
# the layer where the pod is stuck, and exits non-zero:
#   1  no node yet: stuck at the scheduler
#   2  on a node, container not running: stuck at the kubelet
#   3  no single settled pod to judge (missing, or a rollout still going)
set -uo pipefail
app=${1:?usage: check.sh <sched-fail|pull-fail>}
case "$app" in
sched-fail|pull-fail) ;;
*) echo "usage: check.sh <sched-fail|pull-fail>" >&2; exit 9 ;;
esac

# One poll: the state of the single live pod of the Deployment, as
# "<state>|<pod>|<node>|<detail>". Pods being deleted are ignored, and a pod
# that does not match the current pod template yet (rollout still going)
# counts as "moving".
poll() {
    local tpl live n name del node phase ready waiting sched image cpu
    tpl=$(kubectl get deployment "$app" \
          -o jsonpath='{.spec.template.spec.containers[0].image}|{.spec.template.spec.containers[0].resources.requests.cpu}' 2>/dev/null)
    [[ -z "$tpl" ]] && { echo "missing|||"; return; }
    live=$(kubectl get pods -l app="$app" -o jsonpath='{range .items[*]}{.metadata.name}|{.metadata.deletionTimestamp}|{.spec.nodeName}|{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}|{.status.containerStatuses[0].state.waiting.reason}|{.status.conditions[?(@.type=="PodScheduled")].reason}|{.spec.containers[0].image}|{.spec.containers[0].resources.requests.cpu}{"\n"}{end}' 2>/dev/null \
           | awk -F'|' '$1 != "" && $2 == ""')
    n=$(grep -c . <<<"$live")
    if [[ "$n" != 1 ]]; then echo "moving||| $n live pods"; return; fi
    IFS='|' read -r name del node phase ready waiting sched image cpu <<<"$live"
    if [[ "$image|$cpu" != "$tpl" ]]; then echo "moving|$name||old pod template"; return; fi
    if [[ -z "$node" ]]; then
        [[ "$sched" == Unschedulable ]] && echo "nonode|$name||$cpu" || echo "moving|$name||"
    elif [[ "$phase" == Running && "$ready" == True ]]; then
        echo "ok|$name|$node|"
    elif [[ "$waiting" =~ ^(ErrImagePull|ImagePullBackOff|InvalidImageName|CrashLoopBackOff|CreateContainerConfigError)$ ]]; then
        echo "stuck|$name|$node|$waiting"
    else
        echo "moving|$name|$node|${waiting:-$phase}"
    fi
}

# Settle on a verdict only after the same state shows on 3 consecutive polls
# (a container without a readinessProbe is Ready the instant it starts, even
# if it crashes a second later). Wait up to 60 seconds.
last=""; same=0
for _ in $(seq 60); do
    cur=$(poll)
    if [[ "$cur" == "$last" ]]; then
        same=$((same+1))
    else
        same=1; last=$cur
    fi
    case "${cur%%|*}" in
    ok|nonode|stuck) (( same >= 3 )) && break ;;
    esac
    sleep 1
done

IFS='|' read -r state pod node detail <<<"$last"
case "$state" in
ok)
    echo "OK       scheduler: pod $pod is placed on node $node"
    echo "OK       kubelet: pod $pod is Running and Ready on $node"
    ;;
nonode)
    msg=$(kubectl get pod "$pod" \
          -o jsonpath='{.status.conditions[?(@.type=="PodScheduled")].message}' \
          | grep -o 'Insufficient [a-z]*' | sort -u | paste -sd, -)
    echo "NOT YET  scheduler: pod $pod has no node (requests.cpu=$detail: ${msg:-see its events})"
    echo "hint     no kubelet has seen this pod yet, so its image is not the problem;"
    echo "hint     read the reason: kubectl get events --field-selector reason=FailedScheduling"
    echo "hint     then lower the request, e.g. kubectl set resources deployment $app --requests=cpu=10m"
    exit 1
    ;;
stuck)
    echo "OK       scheduler: pod $pod is placed on node $node"
    echo "NOT YET  kubelet: the container of pod $pod is waiting: $detail"
    echo "hint     the scheduler is done; the kubelet on $node reports why in the pod's events:"
    echo "hint     kubectl describe pod $pod"
    exit 2
    ;;
missing)
    echo "NOT YET  Deployment $app not found"
    echo "hint     kubectl get deployments"
    exit 3
    ;;
*)
    echo "NOT YET  pods of $app are still changing (${detail:-no pod yet})"
    echo "hint     wait a few seconds and run the check again; kubectl get pods -l app=$app"
    exit 3
    ;;
esac
