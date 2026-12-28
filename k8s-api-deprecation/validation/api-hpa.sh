#!/usr/bin/env bash
# Grader for the k8s-api-deprecation lesson. It checks the HorizontalPodAutoscaler
# api, the one the reader fixes in the exercise, and tells apart how far the fix got.
#
#   0  HPA api exists, scales Deployment api, CPU target averageUtilization 60
#   1  there is no HPA api (the old manifest did not apply) -> negative/api-hpa-v2beta1.yaml
#   2  HPA api scales another object                        -> negative/api-hpa-wrong-target.yaml
#   3  HPA api has no CPU target of 60 in the v2 form       -> negative/api-hpa-memory.yaml
#   9  tool error
#
# Usage: api-hpa.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0
hpa=horizontalpodautoscalers.v2.autoscaling/api

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# The HPA exists right after a successful apply; give it a few seconds anyway.
limit=$(( WAIT < 10 ? WAIT : 10 ))
found=""
for _ in $(seq 1 "$limit"); do
    if kubectl -n "$NS" get "$hpa" >/dev/null 2>&1; then found=1; break; fi
    sleep 1
done
[[ -n $found ]] || bad "there is no HorizontalPodAutoscaler api" 1
ok "HorizontalPodAutoscaler api exists"

ref=$(kubectl -n "$NS" get "$hpa" \
  -o jsonpath='{.spec.scaleTargetRef.kind}/{.spec.scaleTargetRef.name}')
[[ $ref == Deployment/api ]] || bad "HPA api scales $ref, not Deployment/api" 2
ok "it scales Deployment/api"

q='{.spec.metrics[?(@.resource.name=="cpu")].resource.target.averageUtilization}'
cpu=$(kubectl -n "$NS" get "$hpa" -o jsonpath="$q")
[[ $cpu == 60 ]] || bad "CPU target averageUtilization is '${cpu}', not 60" 3
ok "CPU target averageUtilization 60"
echo "checks=$checks"
