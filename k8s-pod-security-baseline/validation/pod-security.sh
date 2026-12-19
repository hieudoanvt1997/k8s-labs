#!/usr/bin/env bash
# Five checks for the k8s-pod-security-baseline lesson.
#
# The exit code CLASSIFIES the failure. Telling "nothing is running" apart from
# "running but not hardened" is the whole point of the lesson: a check that only
# counts pods would pass a Deployment that runs fine with every privilege open.
#
#   0  all five checks pass
#   1  the namespace has no Pod Security Admission label
#   2  no pod could run                         -> negative/privileged-deploy.yaml
#   3  pods run but securityContext is missing  -> negative/no-hardening.yaml
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=2
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
# jsonpath comes first, the remaining arguments expand into several words; see
# the note in the validation of the k8s-reconciliation-loop lesson.
jp()  { local path=$1; shift; kubectl -n "$NS" get "$@" -o jsonpath="$path" 2>/dev/null; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - the namespace must enforce baseline. Without this label everything below
#     is only the goodwill of whoever wrote the manifest.
enforce=$(kubectl get ns "$NS" \
    -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}' 2>/dev/null)
[[ "$enforce" == "baseline" || "$enforce" == "restricted" ]] \
  || bad "namespace $NS enforces '${enforce:-<none>}', want baseline" 1
ok "namespace enforces profile $enforce"

# 2 - enough Ready pods within the wait
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(jp '{.status.readyReplicas}' deploy/web); ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "only $ready/$WANT pods Ready after ${WAIT}s: no pod could run" 2
ok "$WANT pods Ready"

# 3 - privilege escalation is blocked
esc=$(jp '{.spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation}' deploy/web)
[[ "$esc" == "false" ]] \
  || bad "allowPrivilegeEscalation = ${esc:-<unset>}, must be false" 3
ok "allowPrivilegeEscalation = false"

# 4 - drop every capability before adding any back
drop=$(jp '{.spec.template.spec.containers[0].securityContext.capabilities.drop}' deploy/web)
[[ "$drop" == '["ALL"]' ]] \
  || bad "capabilities.drop = ${drop:-<unset>}, must be [\"ALL\"]" 3
ok "capabilities.drop = [ALL]"

# 5 - read-only rootfs, and no ServiceAccount token mounted
ro=$(jp '{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}' deploy/web)
[[ "$ro" == "true" ]] || bad "readOnlyRootFilesystem = ${ro:-<unset>}, must be true" 3
tok=$(jp '{.spec.template.spec.automountServiceAccountToken}' deploy/web)
[[ "$tok" == "false" ]] || bad "automountServiceAccountToken = ${tok:-<unset>}, must be false" 3
ok "read-only rootfs, no ServiceAccount token mounted"

printf 'checks=%d\n' "$checks"
exit 0
