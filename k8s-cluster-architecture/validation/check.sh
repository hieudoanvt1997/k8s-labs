#!/usr/bin/env bash
# Self-check for the cluster architecture lab. Run it in the lab namespace.
#
#   bash validation/check.sh components   # every component of the cluster is running
#   bash validation/check.sh scheduled    # kube-scheduler runs, and the pods of web got a node
#   bash validation/check.sh scaled       # exercise: kube-controller-manager runs, web has 3 pods
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero at
# the first check that is not met yet.
set -uo pipefail
want=${1:?usage: check.sh <components|scheduled|scaled>}
cp=lab-control-plane

# phase_on <static pod name>: "<phase> <node>" of a control plane pod in kube-system.
phase_on() {
    kubectl get pod -n kube-system "$1-$cp" \
        -o jsonpath='{.status.phase} {.spec.nodeName}' 2>/dev/null
}

# need_static <component>: exit 1 unless its static pod runs on lab-control-plane.
need_static() {
    if [[ $(phase_on "$1") != "Running $cp" ]]; then
        echo "NOT YET  pod $1-$cp is not running in kube-system"
        echo "hint     is $1.yaml in the static pod folder?"
        echo "hint     docker exec $cp ls /etc/kubernetes/manifests"
        exit 1
    fi
}

# web_ready <n>: wait up to 60 s for n Ready pods of Deployment web.
web_ready() {
    local r=""
    for _ in $(seq 60); do
        r=$(kubectl get deployment web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
        (( ${r:-0} >= $1 )) && return 0
        sleep 1
    done
    return 1
}

case "$want" in
components)
    missing=""
    for c in etcd kube-apiserver kube-controller-manager kube-scheduler; do
        [[ $(phase_on "$c") == "Running $cp" ]] || missing+=" $c"
    done
    if [[ -n "$missing" ]]; then
        echo "NOT YET  control plane pods not running on $cp:$missing"
        echo "hint     docker exec $cp ls /etc/kubernetes/manifests"
        exit 1
    fi
    echo "OK       4 control plane pods run on $cp"
    nodes=$(kubectl get nodes -o name | wc -l)
    proxies=$(kubectl get pods -n kube-system -l k8s-app=kube-proxy \
        --field-selector=status.phase=Running -o name | wc -l)
    if (( proxies != nodes )); then
        echo "NOT YET  $proxies kube-proxy pods are running for $nodes nodes"
        echo "hint     kubectl get pods -n kube-system -l k8s-app=kube-proxy -o wide"
        exit 2
    fi
    echo "OK       one kube-proxy pod runs on each of the $nodes nodes"
    for n in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
        if [[ $(docker exec "$n" systemctl is-active kubelet 2>/dev/null) != active ]]; then
            echo "NOT YET  the kubelet service is not active on node $n"
            echo "hint     docker exec $n systemctl status kubelet"
            exit 3
        fi
    done
    echo "OK       the kubelet service is active on each of the $nodes nodes"
    ;;
scheduled)
    need_static kube-scheduler
    echo "OK       kube-scheduler runs on $cp"
    tpl='{range .items[*]}{.spec.nodeName}{"\n"}{end}'
    nonode=1
    for _ in $(seq 30); do
        nonode=$(kubectl get pods -l app=web -o jsonpath="$tpl" | grep -c '^$')
        [[ $nonode == 0 ]] && break
        sleep 1
    done
    if [[ $nonode != 0 ]]; then
        echo "NOT YET  $nonode pods of web have no node yet"
        echo "hint     kubectl get pods -o wide"
        exit 2
    fi
    echo "OK       every pod of web has a node"
    if ! web_ready 2; then
        echo "NOT YET  web has fewer than 2 Ready pods"
        echo "hint     kubectl describe pod -l app=web"
        exit 3
    fi
    echo "OK       2 pods of web are Ready"
    ;;
scaled)
    need_static kube-controller-manager
    echo "OK       kube-controller-manager runs on $cp"
    r=$(kubectl get deployment web -o jsonpath='{.spec.replicas}' 2>/dev/null)
    if [[ $r != 3 ]]; then
        echo "NOT YET  Deployment web asks for ${r:-no} pods, expected 3"
        echo "hint     kubectl scale deployment web --replicas=3"
        exit 2
    fi
    echo "OK       Deployment web asks for 3 pods"
    if ! web_ready 3; then
        echo "NOT YET  web has fewer than 3 Ready pods"
        echo "hint     kubectl get replicaset; kubectl get pods -o wide"
        exit 3
    fi
    echo "OK       3 pods of web are Ready"
    ;;
*)
    echo "usage: check.sh <components|scheduled|scaled>" >&2
    exit 9
    ;;
esac
