#!/usr/bin/env bash
# Three checks for the k8s-limitrange lesson.
#
#   0  all checks pass
#   1  no LimitRange with container defaults  -> negative/no-defaults.yaml
#   2  web pods carry no values from a LimitRange
#                                             -> negative/web-own-values.yaml
#   3  pod api is not Ready with requests.cpu 300m and a limit >= 300m
#                                             -> negative/api-no-limit.yaml
#   9  tool error
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl is not in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "cannot reach the cluster" 9

# 1. LimitRange team-defaults with a default request and limit for containers.
fmt='{.spec.limits[?(@.type=="Container")].defaultRequest.cpu}/'
fmt+='{.spec.limits[?(@.type=="Container")].default.cpu}'
d=$(kubectl -n "$NS" get limitrange team-defaults -o jsonpath="$fmt" 2>/dev/null)
[[ "$d" =~ ^[^/]+/[^/]+$ ]] \
  || bad "LimitRange team-defaults has no container defaults (got '$d')" 1
ok "LimitRange team-defaults fills in requests/limits cpu=$d"

# 2. Ready web pods whose values were filled in by the LimitRange: the
#    LimitRanger annotation proves the values came from it, not the manifest.
deadline=$((SECONDS + WAIT)); good=""
fmt='{range .items[*]}{.metadata.deletionTimestamp}/{.status.containerStatuses[0].ready}/'
fmt+='{.metadata.annotations.kubernetes\.io/limit-ranger}{"\n"}{end}'
while (( SECONDS < deadline )); do
    rows=$(kubectl -n "$NS" get pods -l app=web -o jsonpath="$fmt" 2>/dev/null \
        | awk -F/ '$1 == ""')
    total=$(grep -c . <<<"$rows")
    filled=$(awk -F/ '$2 == "true" && $3 ~ /LimitRanger plugin set/' <<<"$rows" | grep -c .)
    if (( total > 0 && filled == total )); then good=1; break; fi
    sleep 2
done
[[ -n "$good" ]] \
  || bad "web pods are not Ready with values set by the LimitRange" 2
ok "$total web pod(s) Ready with values set by the LimitRange"

# 3. Pod api keeps its 300m request and runs, which needs a limit >= 300m.
kubectl -n "$NS" wait pod/api --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "pod api is not Ready (missing: its request is above the default limit?)" 3
req=$(kubectl -n "$NS" get pod api -o jsonpath='{.spec.containers[0].resources.requests.cpu}')
[[ "$req" == 300m ]] || bad "pod api has requests.cpu=$req, expected 300m" 3
ok "pod api is Ready with requests.cpu=$req"

printf 'checks=%d\n' "$checks"
exit 0
