#!/usr/bin/env bash
# Which client wrote which part of an object, read from metadata.managedFields.
# One line per writer: manager, operation (and subresource), then what it owns:
# each label and annotation by key, and "spec" or "status" if it owns fields there.
#
#   bash validation/who-wrote.sh pod/web
set -uo pipefail
obj=${1:?usage: who-wrote.sh <kind/name>}
tpl='{{range .metadata.managedFields}}{{.manager}} ({{.operation}}'
tpl+='{{if .subresource}} {{.subresource}}{{end}}):'
tpl+='{{with index .fieldsV1 "f:metadata"}}'
# The key "." marks the map itself, not an entry in it: skip it.
tpl+='{{with index . "f:labels"}}{{range $k, $_ := .}}{{if ne $k "."}} label {{$k}}'
tpl+='{{end}}{{end}}{{end}}'
tpl+='{{with index . "f:annotations"}}{{range $k, $_ := .}}{{if ne $k "."}} annotation {{$k}}'
tpl+='{{end}}{{end}}{{end}}'
tpl+='{{end}}'
tpl+='{{if index .fieldsV1 "f:spec"}} spec{{end}}{{if index .fieldsV1 "f:status"}} status{{end}}'
tpl+='{{"\n"}}{{end}}'
kubectl get "$obj" --show-managed-fields -o go-template="$tpl" | sed 's/f://g'
