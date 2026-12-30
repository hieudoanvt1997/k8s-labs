#!/usr/bin/env bash
# Grader for the k8s-kubelet-cri lesson. It checks that every pod of the
# namespace got through the kubelet's CRI calls, and tells apart the step
# where a pod is stuck.
#
#   0  pod web runs, and every pod of the namespace is running and ready
#   1  there is no pod web, or a pod is still not ready when time runs out
#   2  a pod is stuck at PullImage (ErrImagePull, ImagePullBackOff)
#                                                     -> negative/wrong-tag.yaml
#   3  a container was created but StartContainer failed (StartError)
#                                                     -> negative/wrong-cmd.yaml
#   4  the kubelet could not build a container config, so it never called
#      CreateContainer (CreateContainerConfigError)  -> negative/no-config.yaml
#   9  tool error
#
# Usage: cri.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

q='{range .items[*]}{.metadata.name}|{.metadata.deletionTimestamp}|'
q+='{.status.containerStatuses[*].ready}|{.status.containerStatuses[*].state.waiting.reason}|'
q+='{.status.containerStatuses[*].lastState.terminated.reason}{"\n"}{end}'

# Poll until every pod is ready, or one of them is stuck at a known CRI step.
for _ in $(seq 1 "$WAIT"); do
    web="" pending=""
    while IFS='|' read -r pod deleting ready reason last; do
        [[ -z $pod || -n $deleting ]] && continue
        [[ $pod == web ]] && web=1
        case $reason in
            ErrImagePull|ImagePullBackOff)
                bad "pod $pod is stuck at PullImage ($reason)" 2 ;;
            RunContainerError)
                bad "pod $pod: StartContainer failed ($reason)" 3 ;;
            CreateContainerConfigError)
                bad "pod $pod: no container config, CreateContainer never called" 4 ;;
            CrashLoopBackOff)
                [[ $last == StartError ]] && bad "pod $pod: StartContainer failed ($last)" 3 ;;
        esac
        [[ $ready == true ]] || pending="$pending $pod"
    done < <(k get pods -o jsonpath="$q")
    if [[ -n $web && -z $pending ]]; then break; fi
    sleep 1
done

[[ -n $web ]] || bad "there is no pod web" 1
[[ -z $pending ]] || bad "pods not ready after ${WAIT}s:$pending" 1
ok "pod web is running"
ok "every pod of the namespace is running and ready"
echo "checks=$checks"
