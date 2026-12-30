#!/usr/bin/env bash
# Self-check for the kubelet/CRI lab. Run it in the lab namespace.
#
#   bash validation/check.sh
#
# For every pod of the namespace it says how far the kubelet got:
#   OK       <pod> running on <node>
#   NOT YET  <pod> ...      followed by hint lines: the CRI step that failed and why
# Exit codes:
#   0  pod web exists, and every pod of the namespace is running and ready
#   1  there is no pod web
#   2  at least one pod is not running yet
set -uo pipefail

# last2: the last two ": "-separated parts of a message, the useful end of a runtime error.
last2() { awk -F': ' '{ if (NF >= 2) print $(NF-1) ": " $NF; else print }'; }

# fields <pod>: node|ready|waiting reason|waiting message|last terminated reason|last message
q='{.spec.nodeName}|{.status.containerStatuses[*].ready}|'
q+='{.status.containerStatuses[*].state.waiting.reason}|'
q+='{.status.containerStatuses[*].state.waiting.message}|'
q+='{.status.containerStatuses[*].lastState.terminated.reason}|'
q+='{.status.containerStatuses[*].lastState.terminated.message}'
fields() { kubectl get pod "$1" -o jsonpath="$q" 2>/dev/null; }

web=0
notrunning=0
cols=NAME:.metadata.name,DELETING:.metadata.deletionTimestamp

while read -r pod deleting; do
    [[ -z $pod ]] && continue
    # A pod that is being deleted is on its way out; skip it.
    [[ $deleting != "<none>" ]] && continue
    [[ $pod == web ]] && web=1

    # Give the kubelet a few seconds while it is still creating the container.
    for _ in $(seq 1 15); do
        IFS='|' read -r node ready reason msg last lastmsg < <(fields "$pod")
        [[ $ready == true ]] && break
        [[ -n $reason && $reason != ContainerCreating && $reason != PodInitializing ]] && break
        sleep 1
    done

    if [[ $ready == true ]]; then
        echo "OK       $pod running on $node"
        continue
    fi
    notrunning=1
    case $reason in
        ErrImagePull|ImagePullBackOff)
            echo "NOT YET  $pod: PullImage failed ($reason), no container was created"
            echo "hint     the runtime said: $(echo "$msg" | last2)"
            echo "hint     fix the image name; the kubelet keeps the sandbox and pulls again"
            ;;
        CreateContainerConfigError)
            echo "NOT YET  $pod: the kubelet could not build the container config,"
            echo "         so it never called CreateContainer ($reason)"
            echo "hint     the kubelet said: $msg"
            echo "hint     create what the message names; the kubelet retries on its own"
            ;;
        CreateContainerError)
            echo "NOT YET  $pod: CreateContainer failed ($reason)"
            echo "hint     the runtime said: $(echo "$msg" | last2)"
            ;;
        RunContainerError|CrashLoopBackOff)
            if [[ $reason == RunContainerError || $last == StartError ]]; then
                [[ $reason == RunContainerError ]] || msg=$lastmsg
                echo "NOT YET  $pod: the container was created, StartContainer failed ($reason)"
                echo "hint     the runtime said: $(echo "$msg" | last2)"
                echo "hint     the command of a pod cannot be changed: delete the pod,"
                echo "hint     then apply a manifest with a command that exists in the image"
            else
                echo "NOT YET  $pod: the process started, then exited ($last)"
                echo "hint     read its output: kubectl logs $pod --previous"
            fi
            ;;
        "")
            if [[ -z $node ]]; then
                echo "NOT YET  $pod has no node yet"
            else
                echo "NOT YET  $pod is running on $node but not ready"
            fi
            ;;
        *)
            echo "NOT YET  $pod: $reason"
            echo "hint     the kubelet has not finished; run the script again in a few seconds"
            ;;
    esac
done < <(kubectl get pods --no-headers -o custom-columns="$cols" 2>/dev/null | sort)

if (( ! web )); then
    echo "NOT YET  there is no pod web"
    echo "hint     kubectl apply -f manifests/web.yaml"
    exit 1
fi
(( notrunning )) && exit 2
exit 0
