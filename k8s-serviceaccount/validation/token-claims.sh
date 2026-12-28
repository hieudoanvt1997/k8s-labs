#!/usr/bin/env bash
# Print the claims of a ServiceAccount token that the kubelet wrote into a pod.
#
#   validation/token-claims.sh <pod or deploy/name> <path of the token file>
#
# A token is a JWT: three base64url parts joined by dots. The middle part is
# JSON with the claims the API server signed. This script decodes that part
# (it does not check the signature) and prints:
#   sub        the user name the API server sees: system:serviceaccount:<ns>:<sa>
#   pod        the pod the token is bound to
#   iat        issued at
#   exp        expires at, and how long after iat
#   warnafter  only on tokens the API server extended: after this time it
#              still accepts the token but records it as stale
set -euo pipefail
usage="usage: token-claims.sh <pod|deploy/name> <token-path>"
target=${1:?$usage}
path=${2:?$usage}

prog='split(".")[1] | gsub("-"; "+") | gsub("_"; "/")
  | . + ("=" * ((4 - length % 4) % 4)) | @base64d | fromjson
  | ."kubernetes.io" as $k
  | "sub        \(.sub)",
    "pod        \($k.pod.name // "-")",
    "iat        \(.iat | todate)",
    "exp        \(.exp | todate)   iat + \(.exp - .iat) s",
    if $k.warnafter then
      "warnafter  \($k.warnafter | todate)   iat + \($k.warnafter - .iat) s"
    else empty end'

kubectl exec "$target" -- cat "$path" | jq -R -r "$prog"
