#!/usr/bin/env bash
# Self-check for the Kustomize lab. Run it in the lab namespace, from the
# lesson directory.
#
#   validation/check.sh <overlay directory>     e.g. manifests/overlays/dev
#
# The last part of the directory is the environment (dev, prod): the
# overlay makes Deployment <env>-web, and its app answers <env>.
# Checks, in order, and stops at the first check that is not done yet:
#   1  Deployment <env>-web exists
#   2  the Deployment in the cluster matches what the overlay builds
#      (kubectl diff -k finds no difference)
#   3  every pod of the Deployment is ready and the app answers <env>
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass, 9 usage).
set -uo pipefail
dir=${1:?usage: check.sh <overlay directory>}
dir=${dir%/}
if [[ ! -f $dir/kustomization.yaml ]]; then
    echo "usage: check.sh <overlay directory>; $dir has no kustomization.yaml" >&2
    exit 9
fi
env=$(basename "$dir")
name="$env-web"

# Check 1: the overlay has been applied at least once.
if ! kubectl get deployment "$name" >/dev/null 2>&1; then
    echo "NOT YET  Deployment $name does not exist"
    echo "hint     kubectl kustomize $dir prints what kubectl apply -k sends"
    echo "hint     kubectl apply -k $dir"
    exit 1
fi
echo "OK       Deployment $name exists"

# Check 2: kubectl diff exits 0 for no difference, 1 for a difference,
# and more than 1 when the overlay does not build or the API server
# rejects it.
kubectl diff -k "$dir" >/dev/null 2>&1
rc=$?
if [[ $rc -eq 1 ]]; then
    echo "NOT YET  Deployment $name differs from what $dir builds"
    echo "hint     kubectl diff -k $dir shows what kubectl apply -k would change"
    exit 2
elif [[ $rc -ne 0 ]]; then
    echo "NOT YET  $dir does not build, or the API server rejects it"
    echo "hint     kubectl kustomize $dir; kubectl apply -k $dir --dry-run=server"
    exit 2
fi
echo "OK       Deployment $name matches $dir"

# Check 3: pods ready, and the app answers with the environment name.
if ! kubectl rollout status deployment/"$name" --timeout=60s >/dev/null 2>&1; then
    echo "NOT YET  Deployment $name has not rolled out"
    echo "hint     kubectl get pods -l env=$env"
    exit 3
fi
page=""
for _ in $(seq 1 5); do
    page=$(kubectl exec deploy/"$name" -- wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
if [[ $page != "$env" ]]; then
    echo "NOT YET  the app of $name answers '${page:-nothing}', not '$env'"
    echo "hint     kubectl kustomize $dir | grep -A1 MESSAGE"
    exit 3
fi
ready=$(kubectl get deployment "$name" -o jsonpath='{.status.readyReplicas}')
echo "OK       $ready pod(s) of $name ready, the app answers $page"
