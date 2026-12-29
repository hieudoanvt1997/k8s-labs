#!/usr/bin/env bash
# Grader for the k8s-apiserver-etcd lesson. It checks ConfigMap app, the object
# the reader updates in the exercise, and tells apart how far the update got.
#
#   0  ConfigMap app has size large (the reader's change) and color blue
#      (the colleague's change, written in between)
#   1  there is no ConfigMap app                      -> negative/app-missing.yaml
#   2  size is not large: the reader's write is missing -> negative/app-unchanged.yaml
#   3  color is not blue: a write without the latest
#      resourceVersion erased the colleague's change  -> negative/app-lost-update.yaml
#   9  tool error
#
# Usage: app-config.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-60}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# The ConfigMap exists right after a successful apply; give it a few seconds anyway.
limit=$(( WAIT < 10 ? WAIT : 10 ))
found=""
for _ in $(seq 1 "$limit"); do
    if kubectl -n "$NS" get configmap app >/dev/null 2>&1; then found=1; break; fi
    sleep 1
done
[[ -n $found ]] || bad "there is no ConfigMap app" 1
ok "ConfigMap app exists"

size=$(kubectl -n "$NS" get configmap app -o jsonpath='{.data.size}')
[[ $size == large ]] || bad "size is '$size', not large" 2
ok "size is large"

color=$(kubectl -n "$NS" get configmap app -o jsonpath='{.data.color}')
[[ $color == blue ]] || bad "color is '$color', not blue: the colleague's change is lost" 3
ok "color is blue"
echo "checks=$checks"
