#!/usr/bin/env bash
# Self-check for the kubectl debug lab. Run it in the lab namespace.
#
#   validation/check.sh <pod> <ephemeral-container>
#
# Walks one ephemeral container through the stages of a useful debugging
# session, in order, and stops at the first stage that is not done yet:
#   1  the pod has an ephemeral container with that name
#   2  the kubelet has started it and it is running
#   3  it sees the process of the app container (/whoami)
#   4  it reads the app container's files through /proc/<pid>/root
# Prints one OK line per stage passed, or NOT YET with hints, and exits with
# the number of the stage that failed (0 when all pass, 9 usage or no pod).
set -uo pipefail
usage="usage: check.sh <pod> <ephemeral-container>"
pod=${1:?$usage}
c=${2:?$usage}

if ! kubectl get pod "$pod" >/dev/null 2>&1; then
    echo "NOT YET  pod $pod does not exist"
    echo "hint     kubectl apply -f manifests/$pod.yaml"
    exit 9
fi
app=$(kubectl get pod "$pod" -o jsonpath='{.spec.containers[0].name}')

# Stage 1: kubectl debug adds the container to spec.ephemeralContainers.
names=$(kubectl get pod "$pod" -o jsonpath='{.spec.ephemeralContainers[*].name}')
if [[ " $names " != *" $c "* ]]; then
    echo "NOT YET  pod $pod has no ephemeral container $c"
    echo "hint     kubectl debug $pod --image=busybox:1.37 --container=$c --target=$app -- sleep 1d"
    exit 1
fi
echo "OK       pod $pod has ephemeral container $c"

# Stage 2: the kubelet pulls the image and starts it; give it a few seconds.
jp="{.status.ephemeralContainerStatuses[?(@.name==\"$c\")].state.running.startedAt}"
started=""
for _ in $(seq 1 30); do
    started=$(kubectl get pod "$pod" -o jsonpath="$jp")
    [[ -n $started ]] && break
    sleep 1
done
if [[ -z $started ]]; then
    echo "NOT YET  ephemeral container $c is not running"
    echo "hint     the kubelet never restarts an ephemeral container; once it has"
    echo "hint     stopped, add a new one under another name"
    exit 2
fi
echo "OK       the kubelet started $c"

# Stage 3: without --target the container has a process namespace of its own
# and sees only its own processes.
pid=$(kubectl exec "$pod" -c "$c" -- ps -o pid,args 2>/dev/null |
    awk '$2 == "/whoami" {print $1; exit}')
if [[ -z $pid ]]; then
    echo "NOT YET  $c does not see the process of container $app"
    echo "hint     an ephemeral container cannot be changed; add a new one"
    echo "hint     with --target=$app to share the process namespace of $app"
    exit 3
fi
echo "OK       $c sees /whoami of container $app as PID $pid"

# Stage 4: /proc/<pid>/root is the root directory of that process. Reading
# it needs the SYS_PTRACE capability, since the app runs as another user.
if ! kubectl exec "$pod" -c "$c" -- ls "/proc/$pid/root/whoami" >/dev/null 2>&1; then
    echo "NOT YET  $c cannot read the files of $app through /proc/$pid/root"
    echo "hint     it needs the SYS_PTRACE capability, which kubectl debug adds"
    echo "hint     with the default --profile=general"
    exit 4
fi
echo "OK       $c reads the files of $app through /proc/$pid/root"
