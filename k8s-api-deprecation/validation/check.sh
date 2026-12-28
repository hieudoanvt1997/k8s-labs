#!/usr/bin/env bash
# Self-check for the API versions lab. Run it in the lab namespace.
#
#   validation/check.sh <name>
#
# Checks the HorizontalPodAutoscaler <name> of the Deployment <name>, read
# through autoscaling/v2, and stops at the first check that is not done yet:
#   1  the HPA exists: its manifest was accepted by the API server
#   2  it scales the Deployment <name>
#   3  it has a CPU target in the autoscaling/v2 form (target.averageUtilization)
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass).
set -uo pipefail
name=${1:?usage: check.sh <name>}
hpa=horizontalpodautoscalers.v2.autoscaling/$name

# Check 1: the object exists, whatever version its manifest was written in.
if ! kubectl get "$hpa" >/dev/null 2>&1; then
    echo "NOT YET  there is no HorizontalPodAutoscaler $name"
    echo "hint     apply its manifest; 'no matches for kind' means its apiVersion"
    echo "hint     is not served: compare with kubectl api-versions | grep autoscaling"
    exit 1
fi
echo "OK       HorizontalPodAutoscaler $name exists"

# Check 2: the HPA points at the right Deployment.
ref=$(kubectl get "$hpa" -o jsonpath='{.spec.scaleTargetRef.kind}/{.spec.scaleTargetRef.name}')
if [[ $ref != "Deployment/$name" ]]; then
    echo "NOT YET  it scales $ref, not Deployment/$name"
    echo "hint     set spec.scaleTargetRef to kind Deployment, name $name"
    exit 2
fi
echo "OK       it scales Deployment/$name"

# Check 3: a CPU target, read in the shape autoscaling/v2 gives it.
q='{.spec.metrics[?(@.resource.name=="cpu")].resource.target.averageUtilization}'
cpu=$(kubectl get "$hpa" -o jsonpath="$q")
if [[ -z $cpu ]]; then
    echo "NOT YET  it has no CPU target with target.averageUtilization"
    echo "hint     kubectl explain hpa.spec.metrics.resource --api-version=autoscaling/v2"
    exit 3
fi
echo "OK       CPU target: averageUtilization $cpu"
