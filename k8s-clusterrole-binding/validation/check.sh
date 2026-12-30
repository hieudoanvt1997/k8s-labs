#!/usr/bin/env bash
# Self-check for the RBAC scope lab. Run it in the lab namespace.
#
#   bash validation/check.sh oncall|dev|team-b
#
#   oncall  user oncall reads nodes, and pods in every namespace
#   dev     user dev deletes pods in namespace lab, and only there
#   team-b  user dev also reads pods in team-b, without deleting them
#
# Every check prints OK or NOT YET, followed by hint lines.
# Exit codes: 0 all OK; 1, 2 or 3 the first check that is NOT YET.
set -uo pipefail

state=${1:-}

# can <user> <can-i arguments>: true when the API server answers yes.
can() { kubectl auth can-i "${@:2}" --as="$1" >/dev/null 2>&1; }

# The RBAC authorizer reads bindings from a cache that can lag a moment
# behind kubectl apply: a "yes" we wait for is asked again for 5 seconds.
eventually() {
    for _ in 1 2 3 4 5; do
        can "$@" && return 0
        sleep 1
    done
    return 1
}

case $state in
oncall)
    if eventually oncall list pods -n lab; then
        echo "OK       oncall can list pods in namespace lab"
    else
        echo "NOT YET  oncall cannot list pods in namespace lab"
        echo "hint     bind a role that can get, list and watch pods to user oncall"
        exit 1
    fi
    if ! eventually oncall list nodes -A; then
        echo "NOT YET  oncall cannot list nodes (cluster scope)"
        echo "hint     nodes have no namespace: no Role or RoleBinding applies to them"
        echo "hint     grant them with a ClusterRole and a ClusterRoleBinding"
        exit 1
    fi
    echo "OK       oncall can list nodes (cluster scope)"
    if ! eventually oncall list pods -A; then
        echo "NOT YET  oncall cannot list pods in all namespaces"
        echo "hint     kubectl get pods -A is one request at cluster scope:"
        echo "         only a ClusterRoleBinding grants it"
        exit 2
    fi
    echo "OK       oncall can list pods in all namespaces"
    ;;
dev)
    if ! eventually dev delete pods -n lab; then
        echo "NOT YET  dev cannot delete pods in namespace lab"
        echo "hint     a RoleBinding in namespace lab can point to ClusterRole edit"
        exit 1
    fi
    echo "OK       dev can delete pods in namespace lab"
    if can dev delete pods -n team-b || can dev delete pods -A; then
        echo "NOT YET  dev can delete pods outside namespace lab too"
        echo "hint     a ClusterRoleBinding applies in every namespace; list what dev has:"
        echo "         kubectl get rolebinding,clusterrolebinding -A -o wide | grep dev"
        exit 2
    fi
    echo "OK       dev cannot delete pods in team-b or in all namespaces"
    ;;
team-b)
    if ! eventually dev list pods -n team-b; then
        echo "NOT YET  dev cannot list pods in namespace team-b"
        echo "hint     reading needs a RoleBinding in team-b, to a role that can list pods"
        exit 1
    fi
    echo "OK       dev can list pods in namespace team-b"
    if can dev delete pods -n team-b; then
        echo "NOT YET  dev can delete pods in team-b"
        echo "hint     ClusterRole view reads without changing; edit can delete"
        exit 2
    fi
    echo "OK       dev cannot delete pods in team-b"
    if can dev list pods -A; then
        echo "NOT YET  dev can list pods in all namespaces"
        echo "hint     a ClusterRoleBinding is wider than team-b; use a RoleBinding there"
        exit 3
    fi
    echo "OK       dev cannot list pods in all namespaces"
    ;;
*)
    echo "usage: bash validation/check.sh oncall|dev|team-b" >&2
    exit 9
    ;;
esac
exit 0
