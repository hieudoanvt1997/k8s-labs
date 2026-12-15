#!/usr/bin/env bash
# Self-check for the namespace-boundary lab. Run it in the lab namespace.
#
#   validation/check.sh names           # two Services named api; the short name api
#                                       # from pod client goes to the local one
#   validation/check.sh blocked         # team-b accepts no traffic from your namespace
#   validation/check.sh same-namespace  # a pod inside team-b still reaches team-b's api
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero (1 names, 2 blocked, 3 same-namespace) until every check passes.
set -uo pipefail
want=${1:?usage: check.sh <names|blocked|same-namespace>}
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}
fail=0

ready() {
    # Wait up to $2 seconds for pod client in namespace $1 to be Ready.
    local r=""
    for _ in $(seq "$2"); do
        r=$(kubectl -n "$1" get pod client \
            -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
        [[ "$r" == "True" ]] && return 0
        kubectl -n "$1" get pod client >/dev/null 2>&1 || return 1
        sleep 1
    done
    return 1
}

answers() {
    # Exit 0 if pod client in namespace $1 gets any HTTP answer from URL $2.
    kubectl -n "$1" exec client -- curl -s -m 3 -o /dev/null "$2" >/dev/null 2>&1
}

case "$want" in
names)
    for n in "$ns" team-b; do
        if kubectl -n "$n" get service api >/dev/null 2>&1; then
            echo "OK       Service api exists in namespace $n"
        else
            echo "NOT YET  no Service api in namespace $n"
            echo "hint     kubectl apply -n $n -f manifests/api.yaml"
            fail=1
        fi
    done
    if ! ready "$ns" 30; then
        echo "NOT YET  pod client in $ns is not Ready"
        echo "hint     kubectl apply -f manifests/client.yaml, then wait for it to be Ready"
        exit 1
    fi
    echo "OK       pod client in $ns is Ready"
    first=$(kubectl -n "$ns" exec client -- grep '^search' /etc/resolv.conf | awk '{print $2}')
    if [[ "$first" == "$ns.svc.cluster.local" ]]; then
        echo "OK       search line of client starts with $first"
    else
        echo "NOT YET  search line of client starts with '${first:-nothing}'"
        echo "hint     client needs the default dnsPolicy (ClusterFirst): recreate it from"
        echo "hint     manifests/client.yaml"
        fail=1
    fi
    local_ip=$(kubectl -n "$ns" get service api -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
    short_ip=$(kubectl -n "$ns" exec client -- getent ahostsv4 api 2>/dev/null |
               awk '{print $1; exit}')
    if [[ -n "$local_ip" && "$short_ip" == "$local_ip" ]]; then
        echo "OK       short name api resolves to $short_ip, Service api in $ns"
    else
        echo "NOT YET  short name api resolves to '${short_ip:-nothing}'," \
             "Service api in $ns has '${local_ip:-no ClusterIP}'"
        echo "hint     a short name only finds Services in the caller's own namespace"
        fail=1
    fi
    (( fail )) && exit 1
    ;;
blocked)
    policy=0
    if kubectl -n team-b get networkpolicy team-b-only >/dev/null 2>&1; then
        policy=1
        echo "OK       NetworkPolicy team-b-only exists in team-b"
    else
        echo "NOT YET  team-b has no NetworkPolicy team-b-only"
        echo "hint     kubectl apply -n team-b -f manifests/team-b-only.yaml"
        fail=1
    fi
    # The network plugin applies a new policy a few seconds after it is stored.
    open=1
    for _ in $(seq $(( policy ? 10 : 1 ))); do
        answers "$ns" http://api.team-b || { open=0; break; }
        sleep 1
    done
    if (( open == 0 )); then
        echo "OK       client in $ns gets no answer from api.team-b"
    else
        echo "NOT YET  client in $ns gets an answer from api.team-b"
        if (( policy )); then
            echo "hint     run again in a few seconds; if it stays open, the network plugin"
            echo "hint     of this cluster may not enforce NetworkPolicy"
        else
            echo "hint     nothing between namespaces blocks traffic until team-b has a policy"
        fi
        fail=1
    fi
    (( fail )) && exit 2
    ;;
same-namespace)
    if ready team-b 30; then
        echo "OK       pod client in team-b is Ready"
        reply=$(kubectl -n team-b exec client -- curl -s -m 3 http://api 2>/dev/null)
        if [[ "$reply" == "served-by namespace=team-b" ]]; then
            echo "OK       client in team-b calls http://api and gets: $reply"
        else
            echo "NOT YET  client in team-b calls http://api and gets: '${reply:-no answer}'"
            echo "hint     kubectl get networkpolicy -n team-b: is team-b-only the only policy?"
            fail=1
        fi
    else
        echo "NOT YET  no Ready pod client in team-b"
        echo "hint     the same manifest works there:"
        echo "hint     kubectl apply -n team-b -f manifests/client.yaml"
        fail=1
    fi
    if answers "$ns" http://api.team-b; then
        echo "NOT YET  client in $ns gets an answer from api.team-b"
        echo "hint     bash validation/check.sh blocked"
        fail=1
    else
        echo "OK       client in $ns still gets no answer from api.team-b"
    fi
    (( fail )) && exit 3
    ;;
*)
    echo "usage: check.sh <names|blocked|same-namespace>" >&2
    exit 9
    ;;
esac
exit 0
