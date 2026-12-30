#!/usr/bin/env bash
# Send one SubjectAccessReview to the API server (as the cluster admin) and
# print what the authorizer answered, with its reason. kubectl auth can-i
# asks the same question as a SelfSubjectAccessReview, but prints only
# yes or no.
#
#   bash validation/sar.sh <user> <verb> <resource> [namespace]
#
# No namespace means a request at cluster scope, like kubectl get nodes.
set -uo pipefail

user=${1:?usage: bash validation/sar.sh <user> <verb> <resource> [namespace]}
verb=${2:?missing verb}
resource=${3:?missing resource}
ns=${4:-}

out=$(kubectl create -o jsonpath='{.status.allowed}|{.status.reason}' -f - <<EOF
apiVersion: authorization.k8s.io/v1
kind: SubjectAccessReview
spec:
  user: $user
  resourceAttributes:
    verb: $verb
    resource: $resource
    namespace: "$ns"
EOF
) || exit 9

allowed=${out%%|*}
reason=${out#*|}
printf 'user=%s verb=%s resource=%s namespace="%s"\n' "$user" "$verb" "$resource" "$ns"
printf '  allowed: %s\n' "${allowed:-false}"
printf '  reason:  %s\n' "${reason:-(empty)}"
