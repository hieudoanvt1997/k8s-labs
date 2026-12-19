#!/usr/bin/env bash
# Four checks for the k8s-resource-quota lesson.
#
#   0  all four checks pass
#   1  no ResourceQuota            -> the namespace has no ceiling
#   2  no LimitRange               -> negative/no-limitrange.yaml
#   3  no pod can run              -> negative/quota-too-small.yaml
#   4  pod runs without requests   -> the LimitRange did not fill in defaults
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=2
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1. A ceiling for the whole namespace.
kubectl -n "$NS" get resourcequota team-quota >/dev/null 2>&1 \
  || bad "no ResourceQuota 'team-quota': the namespace has no ceiling" 1
ok "ResourceQuota team-quota exists"

# 2. Defaults for containers. Without them the quota rejects every manifest
#    that declares no resources, and the whole team suddenly cannot deploy.
kubectl -n "$NS" get limitrange team-defaults >/dev/null 2>&1 \
  || bad "no LimitRange 'team-defaults': the quota will reject every pod without requests" 2
ok "LimitRange team-defaults exists"

# 3. Enough Ready pods within the wait limit.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "only $ready/$WANT pods Ready after ${WAIT}s: no pod can run" 3
ok "$WANT pods Ready"

# 4. The pod must HAVE requests even though its manifest declares none. This
#    proves the LimitRange really fills them in, not just that it exists.
# Looks at pod 'solo' on purpose: pods created BEFORE the LimitRange keep
# their empty resources until they are recreated. That is part of the lesson,
# not an error.
req=$(kubectl -n "$NS" get pods -l app=solo \
        -o jsonpath='{.items[0].spec.containers[0].resources.requests.cpu}' 2>/dev/null)
[[ -n "$req" ]] \
  || bad "pod has no requests.cpu: the LimitRange did not fill in defaults" 4
ok "pod got requests.cpu=$req although its manifest declares none"

printf 'checks=%d\n' "$checks"
exit 0
