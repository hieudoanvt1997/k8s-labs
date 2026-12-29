#!/usr/bin/env bash
# Self-check for the resourceVersion lab. Run it in the lab namespace.
#
#   validation/check.sh
#
# Checks ConfigMap app and stops at the first check that is not done yet:
#   1  ConfigMap app exists
#   2  your change is in the cluster: size is large
#   3  your colleague's change is still there: color is blue
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass).
set -uo pipefail

# Check 1: the object exists.
if ! kubectl get configmap app >/dev/null 2>&1; then
    echo "NOT YET  there is no ConfigMap app"
    echo "hint     kubectl apply -f manifests/app-config.yaml"
    exit 1
fi
echo "OK       ConfigMap app exists"

# Check 2: your write reached etcd.
size=$(kubectl get configmap app -o jsonpath='{.data.size}')
if [[ $size != large ]]; then
    echo "NOT YET  size is '$size', not large: your change is not in the cluster"
    echo "hint     a replace rejected with Conflict wrote nothing; read the"
    echo "hint     latest copy (kubectl get -o yaml), edit that one, replace again"
    exit 2
fi
echo "OK       size is large"

# Check 3: your write did not erase the change made in between.
color=$(kubectl get configmap app -o jsonpath='{.data.color}')
if [[ $color != blue ]]; then
    echo "NOT YET  color is '$color', not blue: a write overwrote your colleague's change"
    echo "hint     a copy without the latest resourceVersion replaces the whole object;"
    echo "hint     set color back to blue, then edit the latest copy only"
    exit 3
fi
echo "OK       color is blue: your colleague's change is kept"
