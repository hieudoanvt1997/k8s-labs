#!/usr/bin/env bash
# Self-check for the configmap-reload lab: does nginx in Deployment web serve
# the config version you expect, at every hop from the ConfigMap to the process?
#
#   validation/check.sh v1     # right after the lab is set up
#   validation/check.sh v2     # after kubectl apply -f manifests/web-config-v2.yaml
#
# Three checks, in the order the config travels: the ConfigMap in the API, the
# file kubelet writes into the web container, the answer of the running nginx.
# Prints one OK or NOT YET line per check, a hint under each NOT YET, and exits
# non-zero until all pass: 1 ConfigMap, 3 nginx answer (whatever the file
# holds), 2 only the file in the container.
set -uo pipefail
ver=${1:?usage: check.sh <v1|v2|v3> [namespace]}
want="config=$ver"
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

cm=$(k get configmap web-config -o jsonpath='{.data.default\.conf}' 2>/dev/null \
     | grep -o 'config=v[0-9]*' | head -1)
if [[ "$cm" != "$want" ]]; then
    echo "NOT YET  ConfigMap web-config holds ${cm:-<none>}, expected $want"
    echo "hint     kubectl apply -f manifests/web-config-$ver.yaml"
    exit 1
fi
echo "OK       ConfigMap web-config holds $want"

fail=0
# The file can lag behind the API: kubelet rewrites it on its next sync of the
# pod. Retry a few seconds (also covers a pod that is still starting).
file=""
for _ in $(seq 5); do
    file=$(k exec deploy/web -- cat /etc/nginx/conf.d/default.conf 2>/dev/null \
           | grep -o 'config=v[0-9]*' | head -1)
    [[ "$file" == "$want" ]] && break
    sleep 1
done
if [[ "$file" == "$want" ]]; then
    echo "OK       file /etc/nginx/conf.d/default.conf in container web holds $want"
else
    echo "NOT YET  file /etc/nginx/conf.d/default.conf in container web holds ${file:-<none>}"
    echo "hint     kubelet rewrites the file on its next sync of the pod"
    echo "hint     (up to about a minute): wait, run again"
    fail=2
fi

# Ask the running process through Service web, like another app would. Retry a
# few seconds: after a rollout, Service rules on the node can lag behind.
got=""
for _ in $(seq 10); do
    got=$(k exec client -- curl -s -m 3 http://web 2>/dev/null | head -c 100)
    [[ "$got" == "$want" ]] && break
    sleep 1
done
if [[ "$got" == "$want" ]]; then
    echo "OK       nginx answers $want at http://web"
else
    echo "NOT YET  nginx answers ${got:-<nothing>} at http://web"
    echo "hint     nginx reads its config only at start and on reload:"
    echo "hint     kubectl exec deploy/web -- nginx -s reload   (the running pod)"
    echo "hint     kubectl rollout restart deploy/web           (new pods)"
    fail=3
fi

exit "$fail"
