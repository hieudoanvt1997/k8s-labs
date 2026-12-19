#!/usr/bin/env bash
# Self-check for the labels-selectors lab. Run it in the lab namespace.
#
#   validation/check.sh managed   # web-a runs 2 Ready pods and web-b runs 3, each
#                                 # owned by its ReplicaSet, and no pod made by a
#                                 # ReplicaSet has lost its owner
#   validation/check.sh stray     # pod stray carries app=web, is Ready, and no
#                                 # ReplicaSet has adopted it
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero until every check passes: 1 Deployments, 2 pod without owner, 3 stray.
set -uo pipefail
want=${1:?usage: check.sh <managed|stray>}

# One line per pod that is not being deleted:
#   name <TAB> app label <TAB> pod-template-hash label <TAB> owner <TAB> ready
pods() {
    kubectl get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.deletionTimestamp}{"\t"}{.metadata.labels.app}{"\t"}{.metadata.labels.pod-template-hash}{"\t"}{.metadata.ownerReferences[0].name}{"\t"}{.status.containerStatuses[0].ready}{"\n"}{end}' \
        2>/dev/null | awk -F'\t' -v OFS='\t' '$1 != "" && $2 == "" {print $1, $3, $4, $5, $6}'
}

# Ready pods whose owner is a ReplicaSet of Deployment $1 (named $1-<hash>).
owned() {
    awk -F'\t' -v d="$1" '$4 ~ "^" d "-[a-z0-9]+$" && $5 == "true"' <<<"$2" | grep -c .
}

# Pods created by a ReplicaSet (they carry pod-template-hash) that have no owner.
orphans() {
    awk -F'\t' '$3 != "" && $4 == ""' <<<"$1"
}

case "$want" in
managed)
    # A container without a readinessProbe is Ready the moment it starts, and a
    # ReplicaSet adopts or releases pods a moment after labels change: the state
    # must look the same on 3 polls in a row.
    rows=""; streak=0
    for _ in $(seq 15); do
        rows=$(pods)
        if [[ $(owned web-a "$rows") == 2 && $(owned web-b "$rows") == 3 \
              && -z $(orphans "$rows") ]]; then
            (( ++streak >= 3 )) && break
        else
            streak=0
        fi
        sleep 1
    done
    fail=0
    for pair in web-a:2 web-b:3; do
        d=${pair%%:*}; n=${pair##*:}
        got=$(owned "$d" "$rows")
        rs=$(awk -F'\t' -v d="$d" '$4 ~ "^" d "-" {print $4; exit}' <<<"$rows")
        if [[ "$got" == "$n" ]]; then
            echo "OK       $d: $got Ready pods, owned by ReplicaSet $rs"
        else
            echo "NOT YET  $d: $got Ready pods owned by its ReplicaSet, expected $n"
            echo "hint     kubectl apply -f manifests/two-deployments.yaml, then wait for the pods"
            fail=1
        fi
    done
    lost=$(orphans "$rows")
    if [[ -z "$lost" ]]; then
        echo "OK       every pod with a pod-template-hash label has an owner"
    else
        while IFS=$'\t' read -r name app hash _ _; do
            echo "NOT YET  pod $name (app=$app, pod-template-hash=$hash) has no owner:"
            echo "         no ReplicaSet counts it, and deleting web-a would not delete it"
        done <<<"$lost"
        echo "hint     compare its labels with the selector of the ReplicaSets:"
        echo "hint     kubectl get rs -l app=web -o wide"
        (( fail )) || fail=2
    fi
    exit "$fail"
    ;;
stray)
    if ! kubectl get pod stray >/dev/null 2>&1; then
        echo "NOT YET  there is no pod stray"
        echo "hint     kubectl apply -f manifests/pod-stray.yaml"
        exit 3
    fi
    app=$(kubectl get pod stray -o jsonpath='{.metadata.labels.app}')
    if [[ "$app" == "web" ]]; then
        echo "OK       pod stray carries app=web, the selector of both Deployments"
    else
        echo "NOT YET  pod stray carries app=${app:-<none>}, expected app=web"
        echo "hint     kubectl label pod stray app=web --overwrite"
        exit 3
    fi
    # Give the ReplicaSets time to adopt it, if they would: wait until stray is
    # Ready on 3 polls in a row.
    streak=0
    for _ in $(seq 30); do
        r=$(kubectl get pod stray -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null)
        if [[ "$r" == "true" ]]; then (( ++streak >= 3 )) && break; else streak=0; fi
        sleep 1
    done
    if (( streak < 3 )); then
        echo "NOT YET  pod stray is not Ready"
        echo "hint     kubectl describe pod stray"
        exit 3
    fi
    owner=$(kubectl get pod stray \
        -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}')
    if [[ "$owner" == "/" ]]; then
        echo "OK       pod stray is Ready and has no owner: no ReplicaSet adopted it"
    else
        echo "NOT YET  pod stray is owned by $owner"
        echo "hint     a ReplicaSet adopts a pod that matches its whole selector:"
        echo "hint     kubectl get pod stray --show-labels"
        exit 3
    fi
    sels=$(kubectl get rs -l app=web \
        -o jsonpath='{range .items[*]}{.metadata.name}={.spec.selector.matchLabels.pod-template-hash}{"\n"}{end}')
    while IFS='=' read -r rs hash; do
        [[ -n "$rs" ]] || continue
        if [[ -n "$hash" ]]; then
            echo "OK       ReplicaSet $rs selects app=web,pod-template-hash=$hash"
        else
            echo "NOT YET  ReplicaSet $rs selects pods without pod-template-hash"
            echo "hint     create the ReplicaSets through a Deployment"
            exit 3
        fi
    done <<<"$sels"
    ;;
*)
    echo "usage: check.sh <managed|stray>" >&2
    exit 9
    ;;
esac
exit 0
