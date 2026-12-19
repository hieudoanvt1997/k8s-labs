#!/usr/bin/env bash
# Self-check for the reconciliation loop lab. Run it in the lab namespace.
#
#   validation/check.sh start     # Deployment web: 3 Ready pods through one ReplicaSet
#   validation/check.sh scaled    # the same single ReplicaSet now runs 5 Ready pods
#   validation/check.sh updated   # DEMO=v2 in the pod template: a second ReplicaSet runs
#                                 # the 5 pods and the first one is kept at 0
#   validation/check.sh undone    # back to the template without DEMO: the first ReplicaSet
#                                 # runs the 5 pods again, no third ReplicaSet was created
#
# Three checks: what the Deployment asks for, which ReplicaSet runs the pods,
# and whether that many pods of that ReplicaSet are Ready. Prints one OK line
# per passing check, or NOT YET with a hint, and exits 1 (Deployment),
# 2 (ReplicaSets) or 3 (pods) at the first check that fails.
set -uo pipefail
usage="usage: check.sh start|scaled|updated|undone"
case "${1:-}" in
    start)   want=3; demo="";   want_rs=1 ;;
    scaled)  want=5; demo="";   want_rs=1 ;;
    updated) want=5; demo="v2"; want_rs=2 ;;
    undone)  want=5; demo="";   want_rs=2 ;;
    *) echo "$usage" >&2; exit 9 ;;
esac
state=$1

# 1 - the Deployment asks for the expected number of pods and pod template.
spec=$(kubectl get deployment web -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ -z "$spec" ]]; then
    echo "NOT YET  Deployment web not found in this namespace"
    echo "hint     kubectl apply -f manifests/web.yaml"
    exit 1
fi
if [[ "$spec" != "$want" ]]; then
    echo "NOT YET  Deployment web asks for $spec pods, expected $want"
    echo "hint     kubectl scale deployment web --replicas=$want"
    exit 1
fi
env_q='{.spec.template.spec.containers[0].env[?(@.name=="DEMO")].value}'
got=$(kubectl get deployment web -o jsonpath="$env_q" 2>/dev/null)
if [[ "$got" != "$demo" ]]; then
    if [[ -n "$demo" ]]; then
        echo "NOT YET  the pod template of Deployment web has no DEMO=$demo"
        echo "hint     kubectl set env deployment/web DEMO=$demo"
    else
        echo "NOT YET  the pod template of Deployment web still sets DEMO=$got"
        if [[ "$state" == undone ]]; then
            echo "hint     kubectl rollout history deployment/web   (then: kubectl rollout undo)"
        else
            echo "hint     kubectl set env deployment/web DEMO-"
        fi
    fi
    exit 1
fi
if [[ -n "$demo" ]]; then tpl="DEMO=$demo in the pod template"; else tpl="no DEMO in the pod template"; fi
echo "OK       Deployment web asks for $want pods, $tpl"

# 2 - the ReplicaSets owned by this Deployment (matched by UID; ReplicaSets
# being deleted are ignored), oldest first. Exactly one of them may want pods.
# Right after a change the Deployment controller needs a moment, and during a
# rollout two ReplicaSets run pods at once: retry for up to 60 seconds.
dep_uid=$(kubectl get deployment web -o jsonpath='{.metadata.uid}')
rs_q='{range .items[*]}{.metadata.name}/{.metadata.uid}/{.metadata.deletionTimestamp}/'
rs_q+='{.spec.replicas}/{.metadata.ownerReferences[0].uid}{"\n"}{end}'
rs=""; active=""; n_rs=0; n_active=0
for _ in $(seq 30); do
    rs=$(kubectl get replicasets -l app=web --sort-by=.metadata.creationTimestamp \
         -o jsonpath="$rs_q" 2>/dev/null | awk -F/ -v d="$dep_uid" '$3 == "" && $5 == d')
    n_rs=$(grep -c . <<<"$rs")
    active=$(awk -F/ '$4 > 0' <<<"$rs")
    n_active=$(grep -c . <<<"$active")
    if (( n_rs == want_rs && n_active == 1 )) && [[ $(cut -d/ -f4 <<<"$active") == "$want" ]]; then
        break
    fi
    sleep 2
done
if (( n_active != 1 )); then
    echo "NOT YET  $n_active ReplicaSets of Deployment web want pods, expected 1"
    echo "hint     kubectl rollout status deployment/web   (a rollout may still be running)"
    exit 2
fi
IFS=/ read -r rs_name rs_uid _ rs_want _ <<<"$active"
if [[ "$rs_want" != "$want" ]]; then
    echo "NOT YET  ReplicaSet $rs_name wants $rs_want pods, expected $want"
    echo "hint     the Deployment controller updates it within seconds; run the script again"
    exit 2
fi
if (( n_rs != want_rs )); then
    echo "NOT YET  Deployment web has $n_rs ReplicaSets, expected $want_rs"
    echo "hint     kubectl get replicasets -l app=web"
    exit 2
fi
first=$(head -n 1 <<<"$rs" | cut -d/ -f1)
case "$state" in
    start|scaled)
        echo "OK       ReplicaSet $rs_name wants $want pods, the only ReplicaSet of Deployment web" ;;
    updated)
        if [[ "$rs_name" == "$first" ]]; then
            echo "NOT YET  the first ReplicaSet $rs_name still runs the pods"
            echo "hint     kubectl rollout status deployment/web"
            exit 2
        fi
        echo "OK       ReplicaSet $rs_name wants $want pods, the first one ($first) is kept at 0" ;;
    undone)
        if [[ "$rs_name" != "$first" ]]; then
            echo "NOT YET  ReplicaSet $rs_name runs the pods, not the first one ($first)"
            echo "hint     kubectl rollout undo deployment/web"
            exit 2
        fi
        other=$(tail -n 1 <<<"$rs" | cut -d/ -f1)
        echo "OK       the first ReplicaSet $rs_name wants $want pods again, $other is kept at 0" ;;
esac

# 3 - exactly N pods that are not being deleted, all owned by that ReplicaSet
# and Ready. nginx has no readinessProbe, so a container counts as Ready the
# moment it starts: require the same picture on 3 polls in a row.
pod_q='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
pod_q+='{.metadata.ownerReferences[0].uid}/{.status.containerStatuses[0].ready}{"\n"}{end}'
streak=0; total=0; ready=0
for _ in $(seq 30); do
    live=$(kubectl get pods -l app=web -o jsonpath="$pod_q" 2>/dev/null | awk -F/ '$2 == ""')
    total=$(grep -c . <<<"$live")
    ready=$(awk -F/ -v r="$rs_uid" '$3 == r && $4 == "true"' <<<"$live" | grep -c .)
    if (( total == want && ready == want )); then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
if (( streak < 3 )); then
    echo "NOT YET  $ready of $want pods of ReplicaSet $rs_name are Ready ($total pods in total)"
    echo "hint     kubectl get pods -l app=web"
    echo "hint     kubectl describe pod <name>   (the Events at the bottom say why)"
    exit 3
fi
echo "OK       $want pods Ready, all owned by ReplicaSet $rs_name"
exit 0
