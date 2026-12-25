#!/usr/bin/env bash
# Self-check for the "who runs it again" lab. Run it in the lab namespace.
#
#   bash validation/check.sh before           # pod solo and Deployment web run on lab-worker
#   bash validation/check.sh restarted        # the kubelet restarted the container of solo
#   bash validation/check.sh node-down        # lab-worker is off: web moved, solo did not
#   bash validation/check.sh solo-deployment  # exercise: solo runs from a Deployment
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <before|restarted|node-down|solo-deployment>}

node_ready() {
    kubectl get node "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null
}
pod_get() { kubectl get pod "$1" -o jsonpath="$2" 2>/dev/null; }
ready='{.status.conditions[?(@.type=="Ready")].status}'

# live_pod <deployment>: "pod node" of a Ready pod of that Deployment, not being
# deleted, on a node whose Ready condition is True. Empty if there is none.
live_pod() {
    local tpl='{range .items[*]}{.metadata.name}|{.metadata.ownerReferences[*].name}|'
    tpl+='{.spec.nodeName}|{.metadata.deletionTimestamp}{"\n"}{end}'
    local pod rs node gone owner
    while IFS='|' read -r pod rs node gone; do
        [[ -n "$pod" && -n "$rs" && -n "$node" && -z "$gone" ]] || continue
        owner=$(kubectl get replicaset "$rs" \
            -o jsonpath='{.metadata.ownerReferences[?(@.kind=="Deployment")].name}' 2>/dev/null)
        [[ "$owner" == "$1" ]] || continue
        [[ $(pod_get "$pod" "$ready") == True && $(node_ready "$node") == True ]] || continue
        echo "$pod $node"; return
    done < <(kubectl get pods -l "app=$1" -o jsonpath="$tpl" 2>/dev/null)
}

case "$want" in
before)
    if [[ $(node_ready lab-worker) != True ]]; then
        echo "NOT YET  node lab-worker is not Ready"
        echo "hint     this lab needs a fresh cluster: kubectl get nodes"
        exit 1
    fi
    echo "OK       node lab-worker is Ready"
    ok=""
    for _ in $(seq 30); do
        [[ $(pod_get solo "$ready") == True && $(pod_get solo '{.spec.nodeName}') == lab-worker ]] \
            && ok=1 && break
        sleep 1
    done
    if [[ -z "$ok" ]]; then
        echo "NOT YET  pod solo is not Ready on lab-worker"
        echo "hint     kubectl apply -f manifests/solo.yaml, then kubectl get pod solo -o wide"
        exit 2
    fi
    echo "OK       pod solo is Ready on lab-worker (created directly, no owner)"
    lp=""
    for _ in $(seq 30); do lp=$(live_pod web); [[ "$lp" == *" lab-worker" ]] && break; sleep 1; done
    if [[ "$lp" != *" lab-worker" ]]; then
        echo "NOT YET  Deployment web has no Ready pod on lab-worker"
        echo "hint     kubectl apply -f manifests/web.yaml, then kubectl rollout status deployment/web"
        exit 3
    fi
    echo "OK       pod ${lp% *} of Deployment web is Ready on lab-worker"
    ;;
restarted)
    n=0
    for _ in $(seq 30); do
        n=$(pod_get solo '{.status.containerStatuses[0].restartCount}'); (( ${n:-0} >= 1 )) && break
        sleep 1
    done
    if (( ${n:-0} < 1 )); then
        echo "NOT YET  the container of pod solo has not restarted (restarts=${n:-?})"
        echo "hint     kill the main process of that container on lab-worker, then run this again"
        exit 1
    fi
    echo "OK       the container of pod solo restarted $n time(s)"
    ok=""
    for _ in $(seq 30); do
        [[ $(pod_get solo "$ready") == True && $(pod_get solo '{.spec.nodeName}') == lab-worker ]] \
            && ok=1 && break
        sleep 1
    done
    if [[ -z "$ok" ]]; then
        echo "NOT YET  pod solo is not Ready on lab-worker yet"
        echo "hint     kubectl get pod solo -o wide --watch"
        exit 2
    fi
    echo "OK       the same pod solo is Ready again, still on lab-worker"
    ;;
node-down)
    s=""
    for _ in $(seq 90); do s=$(node_ready lab-worker); [[ "$s" != True ]] && break; sleep 1; done
    if [[ "$s" == True ]]; then
        echo "NOT YET  node lab-worker is still Ready"
        echo "hint     docker kill lab-worker; its Ready condition changes about 50 s later"
        exit 1
    fi
    echo "OK       node lab-worker is not Ready (Ready=${s:-missing})"
    lp=""
    for _ in $(seq 90); do lp=$(live_pod web); [[ -n "$lp" ]] && break; sleep 1; done
    if [[ -z "$lp" ]]; then
        echo "NOT YET  Deployment web has no Ready pod on a Ready node"
        echo "hint     wait: the replacement comes about 10 s after the node turns NotReady"
        exit 2
    fi
    echo "OK       pod ${lp% *} of Deployment web is Ready on ${lp#* }"
    gone=""
    for _ in $(seq 30); do gone=$(pod_get solo '{.metadata.deletionTimestamp}'); [[ -n "$gone" ]] && break; sleep 1; done
    if [[ -z "$gone" ]]; then
        echo "NOT YET  pod solo is not marked for deletion yet"
        echo "hint     pods leave an unreachable node after tolerationSeconds (10 s here)"
        exit 3
    fi
    echo "OK       pod solo is marked for deletion on lab-worker, and nothing replaces it"
    ;;
solo-deployment)
    if ! kubectl get deployment solo >/dev/null 2>&1; then
        echo "NOT YET  there is no Deployment solo"
        echo "hint     copy manifests/web.yaml, change web to solo, then kubectl apply -f it"
        exit 1
    fi
    echo "OK       Deployment solo exists"
    lp=""
    for _ in $(seq 60); do lp=$(live_pod solo); [[ -n "$lp" ]] && break; sleep 1; done
    if [[ -z "$lp" ]]; then
        echo "NOT YET  Deployment solo has no Ready pod on a Ready node"
        echo "hint     kubectl rollout status deployment/solo; check nodeSelector and replicas"
        exit 2
    fi
    echo "OK       pod ${lp% *} of Deployment solo is Ready on ${lp#* }"
    ;;
*)
    echo "usage: check.sh <before|restarted|node-down|solo-deployment>" >&2
    exit 9
    ;;
esac
