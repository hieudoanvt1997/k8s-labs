#!/usr/bin/env bash
# Wait until the kubelet writes a new token into a pod, then tell how old the
# previous token was at that moment.
#
#   validation/wait-new-token.sh <pod> <path of the token file> [timeout_s]
#
# Reads iat (issued at) of the token in the file now, polls every 5 s until the
# file holds a token with a different iat, and prints both iat values and the
# seconds between them. Exits 1 if no new token came within timeout_s
# (default 900).
set -euo pipefail
usage="usage: wait-new-token.sh <pod> <token-path> [timeout_s]"
pod=${1:?$usage}
path=${2:?$usage}
limit=${3:-900}

iat_of() {
    kubectl exec "$pod" -- cat "$path" \
      | jq -R -r 'split(".")[1] | gsub("-"; "+") | gsub("_"; "/")
          | . + ("=" * ((4 - length % 4) % 4)) | @base64d | fromjson | .iat'
}

old=$(iat_of)
start=$(date +%s)
while :; do
    new=$(iat_of)
    [[ $new != "$old" ]] && break
    if (( $(date +%s) - start > limit )); then
        echo "no new token after ${limit}s" >&2
        exit 1
    fi
    sleep 5
done
echo "old token  iat $(jq -n -r --argjson t "$old" '$t | todate')"
echo "new token  iat $(jq -n -r --argjson t "$new" '$t | todate')"
echo "the old token was $((new - old)) s old when the kubelet replaced it"
