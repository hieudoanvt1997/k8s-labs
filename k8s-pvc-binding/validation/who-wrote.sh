#!/usr/bin/env bash
# Which component wrote which field of an object, read from metadata.managedFields.
# One line per writer: manager, operation (and subresource), then the fields it
# owns. Annotations are listed by key; other fields as <section>.<field>.
#
#   bash validation/who-wrote.sh pvc/data
set -uo pipefail
obj=${1:?usage: who-wrote.sh <kind/name>}
tpl='{{range .metadata.managedFields}}{{.manager}} ({{.operation}}{{if .subresource}} {{.subresource}}{{end}}):'
tpl+='{{range $k, $v := .fieldsV1}}{{if eq $k "f:metadata"}}{{range $a, $b := $v}}'
tpl+='{{if eq $a "f:annotations"}}{{range $n, $_ := $b}} {{$n}}{{end}}{{end}}{{end}}'
tpl+='{{else}}{{range $n, $_ := $v}} {{$k}}.{{$n}}{{end}}{{end}}{{end}}{{"\n"}}{{end}}'
kubectl get "$obj" --show-managed-fields -o go-template="$tpl" | sed 's/f://g'
