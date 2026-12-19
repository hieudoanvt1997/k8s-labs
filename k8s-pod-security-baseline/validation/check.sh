#!/usr/bin/env bash
# Self-check for the Pod Security Admission lab. Run it in the lab namespace.
#
#   validation/check.sh hardened   # deployment web runs with the four settings
#   validation/check.sh enforced   # the namespace rejects privileged pods
#                                  # and none is left running
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <hardened|enforced>}
here=$(cd "$(dirname "$0")" && pwd)
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}

# Ready web pods, skipping pods that are being deleted.
ready_web() {
    kubectl get pods -l app=web -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.deletionTimestamp}{" "}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' \
        | awk 'NF == 2 && $2 == "True" { print $1 }'
}

hardened() {
    local want_pods good=0 pods="" n=0
    want_pods=$(kubectl get deployment web -o jsonpath='{.spec.replicas}' 2>/dev/null)
    if [[ -z "$want_pods" ]]; then
        echo "NOT YET  deployment web does not exist in namespace $ns"
        echo "hint     kubectl apply -f manifests/"
        exit 1
    fi
    # A container without a readinessProbe is Ready as soon as it starts, even
    # if it crashes a second later: require the count on 3 polls in a row.
    for _ in $(seq 30); do
        pods=$(ready_web)
        n=$(grep -c . <<<"$pods")
        if [[ "$n" == "$want_pods" ]]; then good=$((good + 1)); else good=0; fi
        (( good >= 3 )) && break
        sleep 1
    done
    if (( good < 3 )); then
        echo "NOT YET  deployment web has $n/$want_pods pods Ready"
        echo "hint     kubectl get pods -l app=web; kubectl logs deployment/web"
        echo "hint     with readOnlyRootFilesystem nginx needs emptyDir volumes for its write paths"
        exit 1
    fi
    echo "OK       deployment web has $n/$want_pods pods Ready"

    local c='{.spec.template.spec.containers[0].securityContext'
    local esc ro drop add tok
    esc=$(kubectl get deployment web -o jsonpath="$c.allowPrivilegeEscalation}")
    ro=$(kubectl get deployment web -o jsonpath="$c.readOnlyRootFilesystem}")
    drop=$(kubectl get deployment web -o jsonpath="$c.capabilities.drop[*]}")
    add=$(kubectl get deployment web -o jsonpath="$c.capabilities.add[*]}")
    tok=$(kubectl get deployment web -o jsonpath='{.spec.template.spec.automountServiceAccountToken}')
    if [[ "$esc" != "false" || "$ro" != "true" ]]; then
        echo "NOT YET  allowPrivilegeEscalation=${esc:-unset}, readOnlyRootFilesystem=${ro:-unset}"
        echo "hint     set allowPrivilegeEscalation: false and readOnlyRootFilesystem: true"
        exit 2
    fi
    echo "OK       allowPrivilegeEscalation=false, readOnlyRootFilesystem=true"
    if [[ "$drop" != "ALL" ]]; then
        echo "NOT YET  capabilities.drop is '${drop:-unset}'"
        echo "hint     drop ALL, then add back only what the process needs"
        exit 2
    fi
    echo "OK       capabilities: drop ALL, add ${add:-nothing}"
    if [[ "$tok" != "false" ]]; then
        echo "NOT YET  automountServiceAccountToken is '${tok:-unset}'"
        echo "hint     set automountServiceAccountToken: false in the pod template"
        exit 2
    fi
    echo "OK       automountServiceAccountToken=false"

    # Trust the process, not the manifest: count the bits of CapBnd.
    local pod bnd bits v
    pod=$(head -n 1 <<<"$pods")
    bnd=$(kubectl exec "$pod" -- grep '^CapBnd' /proc/1/status 2>/dev/null | awk '{ print $2 }')
    if [[ -z "$bnd" ]]; then
        echo "NOT YET  cannot read /proc/1/status in pod $pod"
        echo "hint     kubectl exec $pod -- grep Cap /proc/1/status"
        exit 2
    fi
    bits=0; v=$((16#$bnd))
    while (( v > 0 )); do bits=$((bits + (v & 1))); v=$((v >> 1)); done
    n=$(wc -w <<<"$add")
    if (( bits != n )); then
        echo "NOT YET  CapBnd of pod $pod is $bnd: $bits capabilities, add lists $n"
        echo "hint     with drop ALL the process keeps exactly the capabilities in add"
        exit 2
    fi
    echo "OK       CapBnd of pod $pod is $bnd: $bits capabilities, as in add"
}

enforced() {
    local enforce ver warn
    enforce=$(kubectl get namespace "$ns" \
              -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')
    ver=$(kubectl get namespace "$ns" \
          -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce-version}')
    warn=$(kubectl get namespace "$ns" \
           -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/warn}')
    if [[ "$enforce" != "baseline" && "$enforce" != "restricted" ]]; then
        echo "NOT YET  namespace $ns enforces '${enforce:-nothing}' (warn=${warn:-none} only warns)"
        echo "hint     kubectl label namespace $ns pod-security.kubernetes.io/enforce=baseline"
        exit 1
    fi
    echo "OK       namespace $ns enforces Pod Security profile $enforce (version ${ver:-latest})"

    # The label only checks new requests: look for privileged pods still running.
    local priv
    priv=$(kubectl get pods -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.deletionTimestamp}{" "}{.spec.containers[*].securityContext.privileged}{"\n"}{end}' \
           | awk 'NF >= 2 && $2 == "true" { print $1 }' | paste -sd, -)
    if [[ -n "$priv" ]]; then
        echo "NOT YET  privileged pod still running: $priv (the label does not remove existing pods)"
        echo "hint     kubectl delete pod ${priv//,/ }"
        exit 2
    fi
    echo "OK       no privileged pod is running in namespace $ns"

    # Ask the API server to create the privileged pod without saving it.
    local out=""
    for _ in $(seq 10); do
        out=$(kubectl create --dry-run=server -f "$here/../violations/privileged-pod.yaml" 2>&1)
        grep -q AlreadyExists <<<"$out" || break
        sleep 1
    done
    if ! grep -q 'violates PodSecurity' <<<"$out"; then
        echo "NOT YET  API server did not reject violations/privileged-pod.yaml"
        echo "         $(head -n 1 <<<"$out")"
        echo "hint     kubectl get namespace $ns --show-labels"
        exit 3
    fi
    echo "OK       API server rejects violations/privileged-pod.yaml (server-side dry run)"
}

case "$want" in
hardened) hardened ;;
enforced) enforced ;;
*)
    echo "usage: check.sh <hardened|enforced>" >&2
    exit 9
    ;;
esac
