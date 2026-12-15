#!/usr/bin/env bash
# Self-check for the request/limit lab. Run it in the lab namespace.
#
#   validation/check.sh scheduled   # the api pod is placed on a node and Running
#   validation/check.sh limited     # ... and its CPU limit 200m is in the cgroup
#   validation/check.sh cache       # pod cache loaded its data, not OOMKilled
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <scheduled|limited|cache>}

api_running() {
    # Wait a few seconds for a rollout to settle: exactly one Running api pod.
    local pods=""
    for _ in $(seq 10); do
        pods=$(kubectl get pods -l app=api --field-selector=status.phase=Running \
               -o jsonpath='{range .items[*]}{.metadata.name} {.spec.nodeName}{"\n"}{end}')
        [[ $(grep -c . <<<"$pods") == 1 ]] && break
        sleep 1
    done
    req=$(kubectl get deployment api \
          -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}')
    if [[ $(grep -c . <<<"$pods") != 1 ]]; then
        pending=$(kubectl get pods -l app=api --field-selector=status.phase=Pending \
                  -o jsonpath='{.items[0].metadata.name}')
        msg=$(kubectl get pods -l app=api --field-selector=status.phase=Pending \
              -o jsonpath='{.items[0].status.conditions[?(@.type=="PodScheduled")].message}' \
              | grep -o 'Insufficient [a-z]*' | sort -u | paste -sd, -)
        echo "NOT YET  pod ${pending:-api} is not Running: requests.cpu=$req (${msg:-no scheduling message})"
        echo "hint     no node has that much room; lower the request, e.g.:"
        echo "hint     kubectl set resources deployment api --requests=cpu=100m"
        exit 1
    fi
    read -r pod node <<<"$pods"
    echo "OK       pod $pod is Running on $node (requests.cpu=$req)"
}

case "$want" in
scheduled)
    api_running
    ;;
limited)
    api_running
    quota=""
    for _ in $(seq 10); do
        quota=$(kubectl exec "$pod" -- cat /sys/fs/cgroup/cpu.max 2>/dev/null)
        [[ "$quota" == "20000 100000" ]] && break
        sleep 1
    done
    lim=$(kubectl get deployment api \
          -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}')
    if [[ "$quota" != "20000 100000" ]]; then
        echo "NOT YET  cpu.max of the api container is '${quota}' (limits.cpu=${lim:-none})"
        echo "hint     kubectl set resources deployment api --limits=cpu=200m"
        exit 2
    fi
    echo "OK       cpu.max of the api container is '$quota' (limits.cpu=$lim)"
    ;;
cache)
    reason=""; loaded=0
    for _ in $(seq 20); do
        reason=$(kubectl get pod cache \
                 -o jsonpath='{.status.containerStatuses[0].state.terminated.reason}' 2>/dev/null)
        [[ -n "$reason" ]] && break
        loaded=$(kubectl logs cache 2>/dev/null | grep -c '^loaded')
        (( loaded > 0 )) && break
        sleep 1
    done
    mem=$(kubectl get pod cache -o jsonpath='{.spec.containers[0].resources.limits.memory}')
    if [[ -n "$reason" ]]; then
        echo "NOT YET  pod cache stopped: $reason with limits.memory=$mem"
        echo "hint     it loads 100 MiB; the pod has stopped for good (restartPolicy: Never),"
        echo "hint     so delete it and apply it again with a larger limits.memory"
        exit 3
    fi
    if (( loaded == 0 )); then
        echo "NOT YET  pod cache has not finished loading"
        echo "hint     kubectl get pod cache; kubectl logs cache"
        exit 3
    fi
    echo "OK       pod cache is Running and loaded 100 MiB (limits.memory=$mem)"
    ;;
*)
    echo "usage: check.sh <scheduled|limited|cache>" >&2
    exit 9
    ;;
esac
