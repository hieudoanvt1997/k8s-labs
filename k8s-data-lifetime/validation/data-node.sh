#!/usr/bin/env bash
# Print the node that holds the volume of PVC <claim> (default: data). The
# local-path provisioner pins each PV it creates to one node, in
# spec.nodeAffinity of the PV.
#
#   bash validation/data-node.sh
set -uo pipefail
claim=${1:-data}
pv=$(kubectl get pvc "$claim" -o jsonpath='{.spec.volumeName}') || exit 1
[[ -n "$pv" ]] || { echo "PVC $claim is not bound to a PV" >&2; exit 1; }
kubectl get pv "$pv" \
    -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]}'
