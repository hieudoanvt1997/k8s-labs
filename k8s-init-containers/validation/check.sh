#!/usr/bin/env bash
# Self-check for the init container lab, run in the namespace of the current
# context.
#
#   validation/check.sh <deployment>
#
# Looks at the newest pod of the Deployment. Prints OK for each init container
# that has exited 0, then for each main container that is ready. Stops at the
# first container that is not done, with NOT YET and a hint. Exits non-zero
# when a check fails:
#   1 the Deployment is missing
#   2 an init container has not exited 0 (or the pod does not exist yet)
#   3 a main container is not ready
set -uo pipefail
d=${1:?usage: check.sh <deployment>}

if ! kubectl get deployment "$d" -o name >/dev/null 2>&1; then
    echo "NOT YET  Deployment $d does not exist"
    echo "hint     kubectl apply -f manifests/$d.yaml"
    exit 1
fi
echo "OK       Deployment $d exists"

# After a change the kubelet needs a moment: wait up to 15 s for the
# Deployment to become available, then report whatever state it is in.
kubectl wait deployment "$d" --for=condition=Available --timeout=15s >/dev/null 2>&1

# The newest pod of the Deployment that is not being deleted.
sel=$(kubectl get deployment "$d" -o jsonpath='{.spec.selector.matchLabels}' \
    | sed -E 's/[{}"]//g; s/:/=/g')
row='{.metadata.creationTimestamp}|{.metadata.name}|{.metadata.deletionTimestamp}{"\n"}'
pod=$(kubectl get pods -l "$sel" -o jsonpath="{range .items[*]}$row{end}" \
    | awk -F'|' '$3 == ""' | sort | tail -n 1 | cut -d'|' -f2)
if [[ -z "$pod" ]]; then
    echo "NOT YET  Deployment $d has no pod yet"
    echo "hint     kubectl describe deployment $d"
    exit 2
fi

# Init containers, in the order the kubelet runs them:
# name|exit code if terminated|running since|waiting reason|last exit code|restarts
irow='{.name}|{.state.terminated.exitCode}|{.state.running.startedAt}|{.state.waiting.reason}'
irow+='|{.lastState.terminated.exitCode}|{.restartCount}{"\n"}'
inits=$(kubectl get pod "$pod" -o jsonpath="{range .status.initContainerStatuses[*]}$irow{end}")
while IFS='|' read -r name code running waiting last restarts; do
    [[ -z "$name" ]] && continue
    if [[ "$code" == "0" ]]; then
        echo "OK       init container $name of $pod exited 0"
        continue
    fi
    if [[ -n "$running" ]]; then
        echo "NOT YET  init container $name of $pod is still running, restarts $restarts"
    elif [[ -n "$code" ]]; then
        echo "NOT YET  init container $name of $pod exited $code, restarts $restarts"
    else
        echo "NOT YET  init container $name of $pod: $waiting, last exit code ${last:-none}," \
            "restarts $restarts"
    fi
    echo "hint     kubectl logs $pod -c $name"
    exit 2
done <<<"$inits"

# Main containers: name|ready|waiting reason
crow='{.name}|{.ready}|{.state.waiting.reason}{"\n"}'
mains=$(kubectl get pod "$pod" -o jsonpath="{range .status.containerStatuses[*]}$crow{end}")
while IFS='|' read -r name ready waiting; do
    [[ -z "$name" ]] && continue
    if [[ "$ready" != "true" ]]; then
        echo "NOT YET  container $name of $pod is not ready${waiting:+ ($waiting)}"
        echo "hint     kubectl describe pod $pod"
        exit 3
    fi
    echo "OK       container $name of $pod is ready"
done <<<"$mains"
exit 0
