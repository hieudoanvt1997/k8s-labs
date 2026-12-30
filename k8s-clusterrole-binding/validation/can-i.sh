#!/usr/bin/env bash
# Ask the API server what a user may do, one `kubectl auth can-i` per row,
# impersonating the user with --as. Pods are asked per namespace (-n). Nodes
# and "pods in all namespaces" are asked with -A, an empty namespace, which is
# the scope of the real request (kubectl get nodes, kubectl get pods -A).
#
#   bash validation/can-i.sh <user>
set -uo pipefail

user=${1:?usage: bash validation/can-i.sh <user>}

printf '%-8s %-22s %s\n' USER REQUEST ANSWER
while read -r args; do
    # can-i prints yes or no; it exits 1 on no, which is not an error here.
    # shellcheck disable=SC2086  # split the row into can-i arguments
    answer=$(kubectl auth can-i $args --as="$user" 2>/dev/null)
    printf '%-8s %-22s %s\n' "$user" "$args" "${answer:-error}"
done <<'ROWS'
list pods -n lab
delete pods -n lab
list pods -n team-b
delete pods -n team-b
list pods -A
list nodes -A
ROWS
