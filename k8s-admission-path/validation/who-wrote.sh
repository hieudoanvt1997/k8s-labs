#!/usr/bin/env bash
# Who wrote each object: bash validation/who-wrote.sh <kind/name>...
#
# For every object prints its owner (metadata.ownerReferences) and one line per
# entry of metadata.managedFields: the manager that wrote it, the kind of write,
# and the subresource ("status" when only the status was written).
# The full data: kubectl get <kind/name> --show-managed-fields -o yaml
set -uo pipefail
[[ $# -ge 1 ]] || { echo "usage: who-wrote.sh <kind/name>..." >&2; exit 9; }
for o in "$@"; do
    kubectl get "$o" -o jsonpath='{.kind}/{.metadata.name}{"  owner: "}{.metadata.ownerReferences[0].kind}{"\n"}' \
        | sed 's/owner: $/owner: none/'
    kubectl get "$o" -o jsonpath='{range .metadata.managedFields[*]}{.manager}{" "}{.operation}{" "}{.subresource}{"\n"}{end}' \
        | sort | awk '{ printf "  %-28s %-8s %s\n", $1, $2, $3 }'
done
