#!/usr/bin/env bash
# Grader for the k8s-init-containers lesson, in the end state of the lesson:
# the Service db exists, so every init container of web exits 0 and nginx in
# web is ready; and the reader fixed the name that the init container of api
# waits for, so api is ready too.
#
#   0  all checks pass
#   1  Deployment web or api is missing
#   2  an init container of the newest pod has not exited 0 within the wait
#   3  a main container of the newest pod is not ready within the wait
#   9  tool error
#
# Usage: init.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# The newest pod of Deployment $1 that is not being deleted.
newest() {
    local row='{.metadata.creationTimestamp}|{.metadata.name}|{.metadata.deletionTimestamp}{"\n"}'
    k get pods -l "app=$1" -o jsonpath="{range .items[*]}$row{end}" \
        | awk -F'|' '$3 == ""' | sort | tail -n 1 | cut -d'|' -f2
}

for d in web api; do
    # 1: the Deployment exists.
    k get deployment "$d" -o name >/dev/null 2>&1 || bad "Deployment $d not found in namespace $NS" 1
    ok "Deployment $d exists in namespace $NS"

    # 2: every init container of the newest pod has exited 0.
    pod=""; done_inits=""; want=""
    for _ in $(seq "$WAIT"); do
        pod=$(newest "$d")
        if [[ -n "$pod" ]]; then
            want=$(k get pod "$pod" -o jsonpath='{.spec.initContainers[*].name}' | wc -w)
            done_inits=$(k get pod "$pod" \
                -o jsonpath='{range .status.initContainerStatuses[*]}{.state.terminated.exitCode}{"\n"}{end}' \
                | grep -cx 0)
            [[ "$done_inits" -eq "$want" ]] && break
        fi
        sleep 1
    done
    [[ -n "$pod" && "$done_inits" -eq "$want" ]] \
        || bad "pod ${pod:-<none>} of $d: ${done_inits:-0} of ${want:-?} init containers exited 0 after ${WAIT}s" 2
    ok "all $want init containers of $pod exited 0"

    # 3: every main container of that pod is ready.
    ready=""
    for _ in $(seq "$WAIT"); do
        ready=$(k get pod "$pod" -o jsonpath='{.status.conditions[?(@.type=="ContainersReady")].status}')
        [[ "$ready" == "True" ]] && break
        sleep 1
    done
    [[ "$ready" == "True" ]] || bad "the main containers of $pod are not ready after ${WAIT}s" 3
    ok "the main containers of $pod are ready"
done

printf 'checks=%d\n' "$checks"
exit 0
