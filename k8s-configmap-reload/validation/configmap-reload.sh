#!/usr/bin/env bash
# Three checks for lesson k8s-configmap-reload.
#
#   0  all three checks pass
#   1  Deployment `web` is not Available (e.g. the ConfigMap volume cannot be
#      mounted, so the container never runs)
#   2  ConfigMap `web-config` is not mounted as a whole-directory volume: the
#      ConfigMap is missing, no volume points at it, or it is mounted through
#      subPath (a subPath file never gets updates)
#   3  the running nginx does not answer with the config now in the ConfigMap
#      (the process has not read the new version, or reads another file)
#   9  tool error
#
# Usage: configmap-reload.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - web is Available. A Deployment condition, not a pod phase: a pod stuck in
# ContainerCreating because of FailedMount never makes the Deployment Available.
kubectl -n "$NS" wait --for=condition=Available deploy/web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment web in $NS is not Available after ${WAIT}s" 1
ok "Deployment web Available"

# 2 - ConfigMap web-config exists and is mounted as a volume, not through subPath.
kubectl -n "$NS" get configmap web-config >/dev/null 2>&1 \
  || bad "no ConfigMap web-config in $NS" 2
vol=$(kubectl -n "$NS" get deploy web \
        -o jsonpath='{range .spec.template.spec.volumes[?(@.configMap.name=="web-config")]}{.name}{end}' 2>/dev/null)
[[ -n "$vol" ]] || bad "Deployment web has no volume pointing at ConfigMap web-config" 2
sub=$(kubectl -n "$NS" get deploy web \
        -o jsonpath="{range .spec.template.spec.containers[*].volumeMounts[?(@.name==\"$vol\")]}{.subPath}{end}" 2>/dev/null)
[[ -z "$sub" ]] || bad "volume $vol is mounted through subPath '$sub': that file never gets ConfigMap updates" 2
ok "ConfigMap web-config mounted as a volume (volume $vol, no subPath)"

# 3 - the nginx process answers with the string now in the ConfigMap. Compared
# with the data in the API, not a constant: the check holds for v1, v2 and v3.
want=$(kubectl -n "$NS" get configmap web-config -o jsonpath='{.data.default\.conf}' 2>/dev/null \
         | grep -o 'config=v[0-9]*' | head -1)
[[ -n "$want" ]] || bad "ConfigMap web-config holds no config=vN string" 2
deadline=$((SECONDS + WAIT)); got=""
while (( SECONDS < deadline )); do
    got=$(kubectl -n "$NS" exec deploy/web -- curl -s -m 3 http://127.0.0.1/ 2>/dev/null | head -c 200)
    [[ "$got" == "$want" ]] && break
    sleep 2
done
[[ "$got" == "$want" ]] \
  || bad "nginx answers '${got:0:60}', the ConfigMap holds '$want'" 3
ok "running nginx answers $want, matching the ConfigMap"

printf 'checks=%d\n' "$checks"
exit 0
