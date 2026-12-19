#!/usr/bin/env bash
# Four checks for the k8s-labels-selectors lesson.
#
#   0  all four checks pass
#   1  the two Deployments do not reach exactly 2 and 3 Ready replicas
#   2  the case the lesson needs is missing (orphan pod, or ReplicaSet selector)
#   3  deploy/web-a not found
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  ERROR missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  ERROR %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

kubectl -n "$NS" get deploy/web-a >/dev/null 2>&1 \
  || bad "deploy/web-a not found in namespace $NS" 3
ok "deploy/web-a exists"

for pair in web-a:2 web-b:3; do
    name=${pair%%:*}; want=${pair##*:}
    deadline=$((SECONDS + WAIT)); r=0
    while (( SECONDS < deadline )); do
        r=$(kubectl -n "$NS" get deploy/"$name" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
        r=${r:-0}; [[ "$r" == "$want" ]] && break; sleep 2
    done
    [[ "$r" == "$want" ]] || bad "$name has $r/$want Ready pods after ${WAIT}s" 1
done
ok "web-a = 2 and web-b = 3 Ready pods"

# Key point 1: the ReplicaSet selector must be WIDER than the Deployment selector.
#
# The whole lesson relies on the Deployment adding pod-template-hash to the
# selector of its ReplicaSet. If a Kubernetes version dropped this behavior,
# the argument "the orphan pod is not adopted" would collapse while every
# other check stays green.
rs_sel=$(kubectl -n "$NS" get rs -l app=web \
           -o jsonpath='{.items[0].spec.selector.matchLabels}' 2>/dev/null)
case "$rs_sel" in
    *pod-template-hash*) ok "the ReplicaSet selector has pod-template-hash" ;;
    *) bad "the ReplicaSet selector has no pod-template-hash (='$rs_sel'): the lesson loses its main argument" 2 ;;
esac

# Key point 2: the orphan pod must EXIST and have NO owner.
deadline=$((SECONDS + WAIT)); owner="not-read"
while (( SECONDS < deadline )); do
    kubectl -n "$NS" get pod stray >/dev/null 2>&1 || { sleep 2; continue; }
    owner=$(kubectl -n "$NS" get pod stray \
              -o jsonpath='{.metadata.ownerReferences[0].name}' 2>/dev/null)
    break
done
kubectl -n "$NS" get pod stray >/dev/null 2>&1 \
  || bad "no pod stray: the orphan pod case could not be set up" 2
[[ -z "$owner" ]] \
  || bad "pod stray has an owner ($owner): adoption behaves differently from what the lesson assumes" 2
ok "pod stray exists and belongs to no controller"

printf 'checks=%d\n' "$checks"
exit 0
