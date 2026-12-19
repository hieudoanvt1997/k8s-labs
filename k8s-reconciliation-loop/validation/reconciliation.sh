#!/usr/bin/env bash
# Four checks for the k8s-reconciliation-loop lab.
#
# Telling "no controller" apart from "a controller that cannot finish" is the
# whole point of the lab: a running pod does not mean something keeps it running.
#
#   0  all four checks pass
#   1  no Deployment: nothing stands behind the pods   -> negative/bare-pods.yaml
#   2  a Deployment, but not enough Ready pods         -> negative/bad-image.yaml
#   3  the ownership chain Pod -> ReplicaSet -> Deployment is broken
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=5            # the lab scales the Deployment to 5
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
# The jsonpath comes FIRST, the rest expands into separate arguments.
# The old signature took the resource in "$1", so `jp 'pods -l app=web' ...` packed
# everything into ONE argv: kubectl looked for a resource literally named
# "pods -l app=web", found none and returned nothing. Silent, since stderr is dropped.
jp()  { local path=$1; shift; kubectl -n "$NS" get "$@" -o jsonpath="$path" 2>/dev/null; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - something must stand behind the pods
kubectl -n "$NS" get deploy/web >/dev/null 2>&1 \
  || bad "no Deployment 'web': pods may run, but nothing keeps them running" 1
ok "Deployment web exists"

# 2 - enough Ready pods within the wait limit
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(jp '{.status.readyReplicas}' deploy/web); ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "only $ready/$WANT pods Ready after ${WAIT}s: the controller is there but cannot finish" 2
ok "$WANT pods Ready"

# 3 - the pod must name a ReplicaSet as its owner, not be an orphan
owner=$(jp '{.items[0].metadata.ownerReferences[0].kind}' pods -l app=web)
[[ "$owner" == "ReplicaSet" ]] \
  || bad "pod owner is '${owner:-<none>}', expected ReplicaSet" 3
ok "Pod belongs to a ReplicaSet"

# 4 - and the ReplicaSet must belong to the Deployment. Without this link
#     neither rolling updates nor cascading deletion work.
rsowner=$(jp '{.items[0].metadata.ownerReferences[0].kind}' rs -l app=web)
[[ "$rsowner" == "Deployment" ]] \
  || bad "ReplicaSet owner is '${rsowner:-<none>}', expected Deployment" 3
ok "ReplicaSet belongs to the Deployment"

printf 'checks=%d\n' "$checks"
exit 0
