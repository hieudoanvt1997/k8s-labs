#!/usr/bin/env bash
# Grader for the k8s-serviceaccount lesson. It checks Deployment report, the
# app the reader fixes in the exercise, and tells apart how far the fix got.
#
#   0  report runs as its own ServiceAccount, which may list pods, and the
#      call from inside the pod gets a PodList
#   1  report has no available pod (e.g. it names a ServiceAccount that does
#      not exist, so no pod can be created)  -> negative/report-missing-sa.yaml
#   2  pods of report run as ServiceAccount default
#                                            -> negative/report-default-sa.yaml
#   3  the ServiceAccount of report may not list pods
#                                            -> negative/report-no-binding.yaml
#   4  RBAC allows it, but the call from inside the pod still fails
#   9  tool error, or Deployment report does not exist
#
# Usage: serviceaccount.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
command -v jq >/dev/null || bad "jq is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9
kubectl -n "$NS" wait deployment/report --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "Deployment report does not exist" 9

kubectl -n "$NS" rollout status deployment/report --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment report has no available pod after ${WAIT}s" 1
ok "Deployment report is rolled out"

sa=$(kubectl -n "$NS" get deployment report -o jsonpath='{.spec.template.spec.serviceAccountName}')
[[ -n $sa && $sa != default ]] || bad "pods of report run as ServiceAccount default" 2
ok "pods of report run as ServiceAccount $sa"

allowed=no
for _ in $(seq 1 10); do
    allowed=$(kubectl -n "$NS" auth can-i list pods --as="system:serviceaccount:$NS:$sa" 2>/dev/null)
    [[ $allowed == yes ]] && break
    sleep 1
done
[[ $allowed == yes ]] || bad "ServiceAccount $sa may not list pods" 3
ok "ServiceAccount $sa may list pods"

kind=""
for _ in $(seq 1 10); do
    kind=$(kubectl -n "$NS" exec deploy/report -- sh /client/list-pods.sh 2>/dev/null \
             | jq -r '.kind // empty' 2>/dev/null)
    [[ $kind == PodList ]] && break
    sleep 1
done
[[ $kind == PodList ]] || bad "list-pods.sh in report got ${kind:-no answer}, not a PodList" 4
ok "list-pods.sh in report got a PodList"
echo "checks=$checks"
