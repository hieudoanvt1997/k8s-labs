#!/usr/bin/env bash
# Self-check for the RBAC get/list lab. Run it in the lab namespace.
#
#   validation/check.sh dev         # dev reads pod web by name and lists pods
#   validation/check.sh app-config  # support reads ConfigMap app-config and nothing else
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero (1 dev, 2 app-config) until every check passes.
#
# Every check asks the API server as that user (--as), so the RBAC authorizer
# answers exactly as it would for a request the user sends.
set -uo pipefail
want=${1:?usage: check.sh <dev|app-config>}
fail=0

bound() {
    # Exit 0 if a RoleBinding in this namespace names user $1.
    kubectl get rolebindings -o jsonpath='{.items[*].subjects[*].name}' 2>/dev/null |
        tr ' ' '\n' | grep -qx "$1"
}

allowed() {
    # allowed <user> <name> <kubectl args...>: exit 0 if the read command, sent
    # as <user>, succeeds and prints <name>. The authorizer reads Roles through
    # a cache, so a Role applied a moment ago can take a second to count: retry
    # for a few seconds when the user has a RoleBinding.
    local user=$1 name=$2 tries=1 out
    shift 2
    bound "$user" && tries=5
    for _ in $(seq "$tries"); do
        out=$(kubectl "$@" --as="$user" -o name 2>/dev/null) &&
            grep -qx "$name" <<<"$out" && return 0
        (( tries > 1 )) && sleep 1
    done
    return 1
}

denied() {
    # denied <user> <verb> <resource>: exit 0 if the API server answers no.
    local user=$1 out
    shift
    out=$(kubectl auth can-i "$@" --as="$user" 2>/dev/null)
    [[ "$out" == no* ]]
}

case "$want" in
dev)
    if kubectl get pod web >/dev/null 2>&1 && kubectl get pod api >/dev/null 2>&1; then
        echo "OK       pods web and api exist"
    else
        echo "NOT YET  pods web and api do not both exist"
        echo "hint     kubectl apply -f manifests/pods.yaml"
        exit 1
    fi
    if allowed dev pod/web get pod web; then
        echo "OK       dev reads pod web by name (verb get)"
    else
        echo "NOT YET  kubectl get pod web --as=dev is Forbidden"
        echo "hint     kubectl apply -f manifests/role-get.yaml (Role pod-reader, verb get)"
        fail=1
    fi
    if allowed dev pod/web get pods; then
        echo "OK       dev lists pods (verb list)"
    else
        echo "NOT YET  kubectl get pods --as=dev is Forbidden"
        echo "hint     kubectl get pods sends a list request: add list to the verbs of"
        echo "hint     Role pod-reader, as manifests/role-get-list.yaml does"
        fail=1
    fi
    (( fail )) && exit 1
    ;;
app-config)
    if kubectl get configmap app-config >/dev/null 2>&1 &&
       kubectl get configmap other-config >/dev/null 2>&1; then
        echo "OK       ConfigMaps app-config and other-config exist"
    else
        echo "NOT YET  ConfigMaps app-config and other-config do not both exist"
        echo "hint     kubectl apply -f manifests/configmaps.yaml"
        exit 2
    fi
    if allowed support configmap/app-config get configmap app-config; then
        echo "OK       support reads ConfigMap app-config by name (verb get)"
    else
        echo "NOT YET  kubectl get configmap app-config --as=support is Forbidden"
        echo "hint     bind user support to a Role with verb get on configmaps"
        fail=1
    fi
    if allowed support configmap/app-config \
            get configmaps --field-selector metadata.name=app-config; then
        echo "OK       support lists app-config with --field-selector metadata.name=app-config"
    else
        echo "NOT YET  support cannot list configmaps, even with metadata.name=app-config"
        echo "hint     kubectl get configmaps sends a list request: the Role needs verb list too"
        fail=1
    fi
    if denied support get configmaps/other-config; then
        echo "OK       support cannot read ConfigMap other-config"
    else
        echo "NOT YET  support can read ConfigMap other-config"
        echo "hint     limit the rule with resourceNames: app-config"
        fail=1
    fi
    if denied support list configmaps; then
        echo "OK       support cannot list every ConfigMap"
    else
        echo "NOT YET  support can list every ConfigMap, other-config included, in full"
        echo "hint     a list returns whole objects: keep list inside resourceNames: app-config"
        fail=1
    fi
    (( fail )) && exit 2
    ;;
*)
    echo "usage: check.sh <dev|app-config>" >&2
    exit 9
    ;;
esac
exit 0
