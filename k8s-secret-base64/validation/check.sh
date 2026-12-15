#!/usr/bin/env bash
# Self-check for the secret-base64 lab. Run it in the lab namespace.
#
#   validation/check.sh pod         # RBAC denies dev the Secret, yet dev reads the
#                                   # password from the log of its own pod secret-reader
#   validation/check.sh deployment  # deployer cannot create pods, yet reads the password
#                                   # from the log of its Deployment deploy-reader
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero (1 pod, 2 deployment) until every check passes.
set -uo pipefail
want=${1:?usage: check.sh <pod|deployment>}
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}
password=s3cr3t-db

can() {
    # Exit 0 if user $1 may do the rest of the arguments in the lab namespace.
    local user=$1
    shift
    kubectl -n "$ns" auth can-i "$@" --as="$user" >/dev/null 2>&1
}

granted() {
    # RBAC applies a new RoleBinding a moment after it is stored: retry for up to
    # 15 seconds, but only when RoleBinding $1 exists.
    local binding=$1
    shift
    kubectl -n "$ns" get rolebinding "$binding" >/dev/null 2>&1 || return 1
    for _ in $(seq 15); do
        can "$@" && return 0
        sleep 1
    done
    return 1
}

no_secret_access() {
    # User $1 must neither get Secret db-pass nor list secrets.
    if can "$1" get secrets/db-pass || can "$1" list secrets; then
        echo "NOT YET  $1 can read secrets from the API"
        echo "hint     remove every rule on secrets from the Role bound to $1"
        return 1
    fi
    echo "OK       $1 cannot get or list secrets from the API"
}

log_has_password() {
    # User $1 reads the log of $2; the container prints right after it starts.
    for _ in $(seq 10); do
        if kubectl -n "$ns" logs "$2" --as="$1" 2>/dev/null | grep -qx "DB_PASS=$password"; then
            echo "OK       $1 reads DB_PASS=$password from the log of $2"
            return 0
        fi
        sleep 1
    done
    echo "NOT YET  $1 finds no DB_PASS=$password in the log of $2"
    echo "hint     kubectl logs $2 --as=$1"
    return 1
}

case "$want" in
pod)
    no_secret_access dev || exit 1
    if ! granted pod-creator dev create pods; then
        echo "NOT YET  dev cannot create pods"
        echo "hint     kubectl apply -f manifests/role-pod-creator.yaml"
        exit 1
    fi
    echo "OK       dev can create pods"
    if ! kubectl -n "$ns" get pod secret-reader >/dev/null 2>&1; then
        echo "NOT YET  no pod secret-reader yet"
        echo "hint     kubectl apply -f manifests/secret-reader.yaml --as=dev"
        exit 1
    fi
    if ! kubectl -n "$ns" wait --for=condition=Ready pod/secret-reader --timeout=60s \
            >/dev/null 2>&1; then
        echo "NOT YET  pod secret-reader is not Ready"
        echo "hint     kubectl describe pod secret-reader: look at Events"
        exit 1
    fi
    echo "OK       pod secret-reader is Ready"
    log_has_password dev pod/secret-reader || exit 1
    ;;
deployment)
    no_secret_access deployer || exit 2
    if can deployer create pods; then
        echo "NOT YET  deployer can create pods"
        echo "hint     bind deployer only to manifests/role-deployer.yaml, no other Role"
        exit 2
    fi
    echo "OK       deployer cannot create pods"
    if ! granted deployer deployer create deployments.apps; then
        echo "NOT YET  deployer cannot create Deployments"
        echo "hint     kubectl apply -f manifests/role-deployer.yaml"
        exit 2
    fi
    echo "OK       deployer can create Deployments"
    if ! kubectl -n "$ns" get deployment deploy-reader >/dev/null 2>&1; then
        echo "NOT YET  no Deployment deploy-reader yet"
        echo "hint     kubectl apply -f manifests/deploy-reader.yaml --as=deployer"
        exit 2
    fi
    if ! kubectl -n "$ns" wait --for=condition=Available deployment/deploy-reader \
            --timeout=60s >/dev/null 2>&1; then
        echo "NOT YET  Deployment deploy-reader is not Available"
        echo "hint     kubectl get pods -l app=deploy-reader, then describe the pod"
        exit 2
    fi
    echo "OK       Deployment deploy-reader is Available"
    log_has_password deployer deploy/deploy-reader || exit 2
    ;;
*)
    echo "usage: check.sh <pod|deployment>" >&2
    exit 9
    ;;
esac
exit 0
