#!/usr/bin/env bash
# Self-check for the Deployment basics lab. Run it in the lab namespace.
#
#   validation/check.sh 3   # Deployment nginx runs 3 Ready pods through one ReplicaSet
#
# Three checks: the Deployment asks for N replicas, it owns exactly one active
# ReplicaSet that wants N pods, and N pods of that ReplicaSet are Ready.
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# 1 (Deployment), 2 (ReplicaSet) or 3 (pods) at the first check that fails.
set -uo pipefail
usage="usage: check.sh <replicas>"
want=${1:?$usage}
[[ "$want" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 9; }

# 1 - the Deployment exists and asks for the expected number of replicas.
spec=$(kubectl get deployment nginx -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ -z "$spec" ]]; then
    echo "NOT YET  Deployment nginx not found in this namespace"
    echo "hint     kubectl apply -f manifests/nginx-deployment.yaml"
    exit 1
fi
if [[ "$spec" != "$want" ]]; then
    echo "NOT YET  Deployment nginx asks for $spec replicas, expected $want"
    echo "hint     kubectl scale deployment nginx --replicas=$want"
    exit 1
fi
echo "OK       Deployment nginx asks for $want replicas"

# 2 - exactly one active ReplicaSet owned by this Deployment (by UID, so a
# ReplicaSet that is being deleted or belongs to an older object is ignored).
# Right after a ReplicaSet is deleted the Deployment controller needs a moment
# to create the new one: retry for up to 20 seconds.
dep_uid=$(kubectl get deployment nginx -o jsonpath='{.metadata.uid}')
rs_q='{range .items[*]}{.metadata.name}/{.metadata.uid}/{.metadata.deletionTimestamp}/'
rs_q+='{.spec.replicas}/{.metadata.ownerReferences[0].uid}{"\n"}{end}'
rs=""
for _ in $(seq 10); do
    rs=$(kubectl get replicasets -l app=nginx -o jsonpath="$rs_q" 2>/dev/null \
         | awk -F/ -v d="$dep_uid" '$3 == "" && $4 > 0 && $5 == d')
    if [[ $(grep -c . <<<"$rs") == 1 && $(cut -d/ -f4 <<<"$rs") == "$want" ]]; then
        break
    fi
    sleep 2
done
n_rs=$(grep -c . <<<"$rs")
if (( n_rs != 1 )); then
    echo "NOT YET  Deployment nginx has $n_rs active ReplicaSets, expected 1"
    echo "hint     kubectl get replicasets -l app=nginx"
    exit 2
fi
IFS=/ read -r rs_name rs_uid _ rs_want _ <<<"$rs"
if [[ "$rs_want" != "$want" ]]; then
    echo "NOT YET  ReplicaSet $rs_name wants $rs_want pods, expected $want"
    echo "hint     the Deployment controller updates it within seconds; run the script again"
    exit 2
fi
echo "OK       ReplicaSet $rs_name wants $want pods (owned by Deployment nginx)"

# 3 - exactly N pods that are not being deleted, all owned by that ReplicaSet
# and Ready. nginx has no readinessProbe, so a container counts as Ready the
# moment it starts: require the same picture on 3 polls in a row.
pod_q='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
pod_q+='{.metadata.ownerReferences[0].uid}/{.status.containerStatuses[0].ready}{"\n"}{end}'
streak=0; total=0; ready=0
for _ in $(seq 30); do
    live=$(kubectl get pods -l app=nginx -o jsonpath="$pod_q" 2>/dev/null | awk -F/ '$2 == ""')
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
    echo "NOT YET  $ready of $want pods of ReplicaSet $rs_name are Ready ($total pods in total, expected $want)"
    echo "hint     kubectl get pods -l app=nginx"
    echo "hint     kubectl describe pod <name>   (the Events at the bottom say why)"
    exit 3
fi
echo "OK       $want pods Ready, all owned by ReplicaSet $rs_name"
exit 0
