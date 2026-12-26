#!/usr/bin/env bash
# Self-check for the sidecar lab, run in the namespace of the current context.
#
#   validation/check.sh <job>
#
# Waits up to 15 s for the Job to complete, then looks at its newest pod.
# Prints OK for each main container that has exited 0, OK for each sidecar
# that has stopped, and OK when the Job is complete. Stops at the first
# check that fails, with NOT YET and a hint. Exits non-zero when a check
# fails:
#   1 the Job is missing
#   2 a main container has not exited 0 (or the pod does not exist yet)
#   3 the main containers are done but the Job is not complete
set -uo pipefail
job=${1:?usage: check.sh <job>}

if ! kubectl get job "$job" -o name >/dev/null 2>&1; then
    echo "NOT YET  Job $job does not exist"
    echo "hint     kubectl apply -f manifests/$job.yaml"
    exit 1
fi
echo "OK       Job $job exists"

# A Job that is about to finish needs a moment: wait up to 15 s.
kubectl wait job "$job" --for=condition=Complete --timeout=15s >/dev/null 2>&1

# The newest pod of the Job that is not being deleted.
row='{.metadata.creationTimestamp}|{.metadata.name}|{.metadata.deletionTimestamp}{"\n"}'
pod=$(kubectl get pods -l "job-name=$job" -o jsonpath="{range .items[*]}$row{end}" \
    | awk -F'|' '$3 == ""' | sort | tail -n 1 | cut -d'|' -f2)
if [[ -z "$pod" ]]; then
    echo "NOT YET  Job $job has no pod yet"
    echo "hint     kubectl describe job $job"
    exit 2
fi

# Main containers: name|exit code if terminated|running since|restarts
crow='{.name}|{.state.terminated.exitCode}|{.state.running.startedAt}|{.restartCount}{"\n"}'
mains=$(kubectl get pod "$pod" -o jsonpath="{range .status.containerStatuses[*]}$crow{end}")
exited=0; left=""
while IFS='|' read -r name code running restarts; do
    [[ -z "$name" ]] && continue
    if [[ -n "$running" ]]; then
        # Still running: not an error by itself, reported with the Job below.
        left="${left:+$left,}$name"
        continue
    fi
    if [[ "$code" != "0" ]]; then
        echo "NOT YET  container $name of $pod has not exited 0" \
            "(exit code ${code:-none}, restarts $restarts)"
        echo "hint     kubectl logs $pod -c $name --previous"
        exit 2
    fi
    exited=$((exited+1))
    echo "OK       container $name of $pod exited 0, restarts $restarts"
done <<<"$mains"
if [[ "$exited" -eq 0 ]]; then
    echo "NOT YET  no container of $pod has exited yet, still running: ${left:-none}"
    echo "hint     kubectl logs $pod --all-containers"
    exit 2
fi

# Sidecars (init containers with restartPolicy: Always) that have stopped.
srow='{.name}|{.state.terminated.exitCode}{"\n"}'
sides=$(kubectl get pod "$pod" -o jsonpath="{range .status.initContainerStatuses[*]}$srow{end}")
while IFS='|' read -r name code; do
    [[ -z "$name" || -z "$code" ]] && continue
    echo "OK       sidecar $name of $pod stopped, exit code $code"
done <<<"$sides"

complete=$(kubectl get job "$job" -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}')
if [[ "$complete" != "True" ]]; then
    phase=$(kubectl get pod "$pod" -o jsonpath='{.status.phase}')
    echo "NOT YET  Job $job is not complete: pod $pod is $phase, still running: ${left:-none}"
    echo "hint     move the container that never exits to initContainers, restartPolicy: Always"
    exit 3
fi
echo "OK       Job $job is complete"
exit 0
