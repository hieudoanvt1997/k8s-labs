#!/usr/bin/env bash
# Grader for the k8s-admission-path lesson: validation/admission-path.sh <ns> [wait]
#
# The exit code CLASSIFIES the failure. "Pod never created" (admission refused
# the controller's request) and "pod created but not running" are two different
# layers, and telling them apart is what the lesson teaches.
#
#   0  all checks pass
#   1  the policy, its binding or Deployment web is missing
#   2  Deployment web exists but no pod was ever created -> negative/label-on-deployment-only.yaml
#   3  pods were created but are not Ready              -> negative/label-ok-crashing.yaml
#   4  the exercise Job report has not completed
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
# jsonpath first, the remaining arguments expand into several words.
jp()  { local path=$1; shift; kubectl -n "$NS" get "$@" -o jsonpath="$path" 2>/dev/null; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1 - the policy is bound with Deny to this namespace, and really rejects a pod
#     without label team (server-side dry run, nothing is stored).
kubectl get validatingadmissionpolicy require-team-label >/dev/null 2>&1 \
  || bad "ValidatingAdmissionPolicy require-team-label is missing" 1
sel=$(kubectl get validatingadmissionpolicybinding require-team-label \
      -o jsonpath='{.spec.matchResources.namespaceSelector.matchLabels.team-label}' 2>/dev/null)
label=$(kubectl get ns "$NS" -o jsonpath='{.metadata.labels.team-label}' 2>/dev/null)
[[ -n "$sel" && "$sel" == "$label" ]] \
  || bad "binding selects team-label='${sel}', namespace $NS has '${label}'" 1
out=""
for _ in $(seq 10); do
    out=$(kubectl -n "$NS" run probe --image=nginx --dry-run=server 2>&1)
    grep -q 'denied request' <<<"$out" && break
    sleep 1
done
grep -q 'denied request' <<<"$out" \
  || bad "a pod without label team was accepted in $NS: $(head -n 1 <<<"$out")" 1
ok "policy require-team-label rejects a pod without label team in $NS"

# 2 - Deployment web exists (the API server accepted it)
want=$(jp '{.spec.replicas}' deploy/web)
[[ -n "$want" ]] || bad "deployment web does not exist" 1
ok "deployment web exists, $want replicas wanted"

# 3 - all replicas Ready within the wait; otherwise classify: no pod at all
#     (admission refused the ReplicaSet) or pods that do not run.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(jp '{.status.readyReplicas}' deploy/web); ready=${ready:-0}
    [[ "$ready" == "$want" ]] && break
    sleep 2
done
if [[ "$ready" != "$want" ]]; then
    pods=$(kubectl -n "$NS" get pods -l app=web -o name 2>/dev/null | grep -c .)
    if [[ "$pods" == 0 ]]; then
        msg=$(kubectl -n "$NS" get events --field-selector reason=FailedCreate \
              -o jsonpath='{.items[-1:].message}' 2>/dev/null)
        bad "no web pod was ever created: ${msg:-no FailedCreate event}" 2
    fi
    bad "$pods web pod(s) exist but only $ready/$want are Ready" 3
fi
ok "$want/$want web pods Ready"

# 4 - every Ready pod carries the label team, taken from the pod template
tmpl=$(jp '{.spec.template.metadata.labels.team}' deploy/web)
[[ -n "$tmpl" ]] || bad "spec.template.metadata.labels has no team" 2
missing=$(kubectl -n "$NS" get pods -l app=web \
          -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.labels.team}{"\n"}{end}' \
          | awk 'NF == 1' | grep -c .)
[[ "$missing" == 0 ]] || bad "$missing web pod(s) without label team" 3
ok "pod template and every web pod carry team=$tmpl"

# 5 - the ReplicaSet that owns the pods was written by the controller, not by hand
owner=$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].metadata.ownerReferences[0].kind}')
[[ "$owner" == ReplicaSet ]] || bad "web pods are owned by '${owner}', want ReplicaSet" 3
ok "web pods are owned by a ReplicaSet"

# 6 - exercise: Job report completed with a labelled pod
done_=$(jp '{.status.conditions[?(@.type=="Complete")].status}' job/report)
[[ "$done_" == True ]] || bad "job report is not Complete" 4
ok "job report is Complete"

printf 'checks=%d\n' "$checks"
exit 0
