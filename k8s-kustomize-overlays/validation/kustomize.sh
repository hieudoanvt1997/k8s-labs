#!/usr/bin/env bash
# Grader for the k8s-kustomize-overlays lesson. It checks Deployment
# prod-web after the exercise (the prod overlay applied with the memory
# patch on the right container) and tells apart how far it got.
#
#   0  prod-web has one container web with memory request 32Mi and limit
#      64Mi, 2 ready pods, and the app answers prod
#   1  Deployment prod-web does not exist   -> negative/no-prod.yaml
#   2  the pod template of prod-web is not what the fixed overlay builds:
#      not exactly one container web with 32Mi / 64Mi
#                                           -> negative/memory-missed.yaml
#   3  prod-web does not have 2 ready pods, or the app does not answer prod
#                                           -> negative/wrong-message.yaml
#   9  tool error
#
# Usage: kustomize.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

kubectl -n "$NS" wait deployment/prod-web --for=create --timeout=20s >/dev/null 2>&1 \
  || bad "Deployment prod-web does not exist" 1
ok "Deployment prod-web exists"

c='{range .spec.template.spec.containers[*]}'
c+='{.name} {.resources.requests.memory} {.resources.limits.memory}{"\n"}{end}'
got=$(kubectl -n "$NS" get deployment prod-web -o jsonpath="$c")
[[ $got == "web 32Mi 64Mi" ]] \
  || bad "containers of prod-web are '${got//$'\n'/; }', not 'web 32Mi 64Mi'" 2
ok "prod-web has one container web with 32Mi / 64Mi"

kubectl -n "$NS" rollout status deployment/prod-web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment prod-web has not rolled out after ${WAIT}s" 3
ready=$(kubectl -n "$NS" get deployment prod-web -o jsonpath='{.status.readyReplicas}')
[[ $ready == 2 ]] || bad "prod-web has ${ready:-0} ready pod(s), not 2" 3
page=""
for _ in $(seq 1 10); do
    page=$(kubectl -n "$NS" exec deploy/prod-web -- \
             wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
[[ $page == prod ]] || bad "the app answers '${page:-nothing}', not prod" 3
ok "2 pods of prod-web ready, the app answers prod"
echo "checks=$checks"
