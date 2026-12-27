#!/usr/bin/env bash
# Self-check for the pod troubleshooting lab. Run it in the lab namespace.
#
#   validation/check.sh <pod>
#
# Walks one pod through the stages it has to pass, in order, and stops at
# the first stage that is not done yet:
#   1  the scheduler has put the pod on a node
#   2  the kubelet on that node has pulled the image
#   3  the container has not stopped since it started
#   4  the container is Ready
# Prints one OK line per stage passed, or NOT YET with hints, and exits with
# the number of the stage that failed (0 when all pass, 9 usage or no pod).
set -uo pipefail
usage="usage: check.sh <pod>"
pod=${1:?$usage}

if ! kubectl get pod "$pod" >/dev/null 2>&1; then
    echo "NOT YET  pod $pod does not exist"
    echo "hint     kubectl apply -f manifests/$pod.yaml"
    exit 9
fi
jp() { kubectl get pod "$pod" -o jsonpath="$1"; }

# Stage 1: a node. Until then only the scheduler writes about the pod.
node=$(jp '{.spec.nodeName}')
if [[ -z $node ]]; then
    echo "NOT YET  pod $pod has no node"
    echo "hint     the scheduler could not place it; its FailedScheduling event says:"
    kubectl get events --field-selector "involvedObject.name=$pod,reason=FailedScheduling" \
        -o jsonpath='{.items[-1:].message}' |
        grep -o '[0-9]* node(s) [^,.]*' | sed 's/^/hint       /'
    exit 1
fi
echo "OK       the scheduler put it on $node"

# Stage 2: the image. The kubelet reports the container as waiting while it
# pulls; give it a few seconds to finish before calling it stuck.
for _ in $(seq 1 15); do
    image_id=$(jp '{.status.containerStatuses[0].imageID}')
    waiting=$(jp '{.status.containerStatuses[0].state.waiting.reason}')
    [[ -n $image_id ]] && break
    case $waiting in
        ErrImagePull|ImagePullBackOff|InvalidImageName) break ;;
    esac
    sleep 1
done
if [[ -z $image_id ]]; then
    echo "NOT YET  the kubelet on $node has no image ${waiting:+($waiting)}"
    echo "hint     read the kubelet's event for the registry's answer:"
    echo "hint     kubectl get events --field-selector involvedObject.name=$pod,reason=Failed"
    exit 2
fi
echo "OK       the kubelet on $node pulled the image"

# Stage 3: the container has run without stopping. lastState keeps the
# reason and exit code of the run before the current one.
last=$(jp '{.status.containerStatuses[0].lastState.terminated.reason}')
code=$(jp '{.status.containerStatuses[0].lastState.terminated.exitCode}')
if [[ -z $last ]]; then
    last=$(jp '{.status.containerStatuses[0].state.terminated.reason}')
    code=$(jp '{.status.containerStatuses[0].state.terminated.exitCode}')
fi
restarts=$(jp '{.status.containerStatuses[0].restartCount}')
if [[ -n $last ]]; then
    echo "NOT YET  the container stopped: $last, exit code $code ($restarts restarts)"
    if [[ $last == OOMKilled ]]; then
        echo "hint     it went over resources.limits.memory; raise the limit in the"
        echo "hint     manifest, then delete the pod and apply the manifest again"
    else
        echo "hint     the app exited by itself; read what it printed before it stopped:"
        echo "hint     kubectl logs $pod"
    fi
    exit 3
fi
echo "OK       the container has not stopped"

# Stage 4: Ready.
if ! kubectl wait "pod/$pod" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
    echo "NOT YET  the container runs but is not Ready"
    echo "hint     kubectl describe pod $pod | grep -A 3 Readiness"
    exit 4
fi
echo "OK       the container is Ready"
