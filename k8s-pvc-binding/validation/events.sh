#!/usr/bin/env bash
# Print the events of ONE object, oldest first: reason, the component that
# reported the event, and its message.
#
#   bash validation/events.sh pvc/data
#   bash validation/events.sh $(kubectl get pod -l app=web -o name)
#
# Events are matched by the object's UID, so events left over from a deleted
# object with the same name are not shown.
set -uo pipefail
obj=${1:?usage: events.sh <kind/name>}
uid=$(kubectl get "$obj" -o jsonpath='{.metadata.uid}') || exit 1
kubectl get events --field-selector "involvedObject.uid=$uid" \
    --sort-by=.metadata.creationTimestamp \
    -o go-template='{{range .items}}{{.reason}}  {{or .reportingComponent .source.component}}  {{.message}}{{"\n"}}{{end}}'
