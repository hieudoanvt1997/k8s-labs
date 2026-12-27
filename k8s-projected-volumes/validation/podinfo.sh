#!/usr/bin/env bash
# Grader for the k8s-projected-volumes lesson. It checks pod api, the pod the
# reader fixes in the exercise, and tells apart how far the fix got.
#
#   0  api is Ready, /etc/podinfo/labels shows track="canary", TRACK=canary
#   1  pod api is not Ready                       -> negative/api-not-ready.yaml
#   2  api has no downwardAPI file of its labels  -> negative/api-no-podinfo.yaml
#   3  the file exists but does not show canary   -> negative/api-stable.yaml
#   4  the file shows canary, TRACK does not (label changed after start)
#   9  tool error, or pod api does not exist
#
# Usage: podinfo.sh <namespace> [wait_seconds]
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
kubectl -n "$NS" wait pod/api --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "pod api does not exist" 9

kubectl -n "$NS" wait pod/api --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "pod api is not Ready after ${WAIT}s" 1
ok "pod api is Ready"

kubectl -n "$NS" exec api -- test -f /etc/podinfo/labels 2>/dev/null \
  || bad "pod api has no file /etc/podinfo/labels" 2
ok "pod api has /etc/podinfo/labels"

# The kubelet rewrites the file a few seconds after a label change.
seen=""
for _ in $(seq 1 20); do
    seen=$(kubectl -n "$NS" exec api -- grep '^track=' /etc/podinfo/labels 2>/dev/null)
    [[ $seen == 'track="canary"' ]] && break
    sleep 1
done
[[ $seen == 'track="canary"' ]] || bad "/etc/podinfo/labels shows ${seen:-no track}" 3
ok "/etc/podinfo/labels shows track=\"canary\""

env=$(kubectl -n "$NS" exec api -- printenv TRACK 2>/dev/null)
[[ $env == canary ]] || bad "TRACK is ${env:-empty}, not canary" 4
ok "TRACK is canary"
echo "checks=$checks"
