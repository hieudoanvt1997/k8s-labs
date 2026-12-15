#!/usr/bin/env bash
# Four checks for lesson k8s-env-vs-volume.
#
#   0  all four checks pass
#   1  pod app is not Ready (e.g. kubelet cannot build the container config
#      because an env var points at a missing key: CreateContainerConfigError)
#   2  env var GREETING does not come from key greeting of ConfigMap app-config
#      (ConfigMap missing, value hard-coded, or a different ConfigMap)
#   3  GREETING of the running process (PID 1) differs from the value now in
#      the ConfigMap: the container was created before the edit and needs a new
#      container (the lesson uses a sh loop as PID 1: /proc/1/environ of nginx
#      no longer holds its environment, see the pitfall in lesson.yaml)
#   4  the ConfigMap is not mounted as a whole-directory volume (subPath only,
#      or not mounted), or the file in that directory does not match the ConfigMap
#   9  tool error
#
# Usage: env-vs-volume.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - pod app is Ready. An env var pointing at a missing key stops kubelet while
# it builds the container config: the pod stays in CreateContainerConfigError.
kubectl -n "$NS" wait --for=condition=Ready pod/app --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "pod app in $NS is not Ready after ${WAIT}s" 1
ok "pod app Ready"

# 2 - GREETING comes from app-config/greeting, and the ConfigMap has that key.
want=$(kubectl -n "$NS" get configmap app-config -o jsonpath='{.data.greeting}' 2>/dev/null) \
  || bad "no ConfigMap app-config in $NS" 2
[[ -n "$want" ]] || bad "ConfigMap app-config has no key greeting" 2
ref=$(kubectl -n "$NS" get pod app \
        -o jsonpath='{range .spec.containers[0].env[?(@.name=="GREETING")]}{.valueFrom.configMapKeyRef.name}/{.valueFrom.configMapKeyRef.key}{end}' 2>/dev/null)
[[ "$ref" == "app-config/greeting" ]] \
  || bad "GREETING does not come from app-config/greeting (got '${ref}')" 2
ok "GREETING comes from ConfigMap app-config, key greeting"

# 3 - the environment of the running process matches the current ConfigMap.
# /proc/1/environ is the environment kubelet handed to the container when it
# created it.
got=$(kubectl -n "$NS" exec app -- cat /proc/1/environ 2>/dev/null | tr '\0' '\n' | grep '^GREETING=')
[[ "$got" == "GREETING=$want" ]] \
  || bad "PID 1 has '${got:-<no GREETING>}', ConfigMap has '$want': container older than the edit" 3
ok "PID 1 has GREETING=$want, matches the ConfigMap"

# 4 - a volume pointing at app-config is mounted as a whole directory (no
# subPath), and the file in it matches the ConfigMap (wait for kubelet's sync).
vol=$(kubectl -n "$NS" get pod app \
        -o jsonpath='{range .spec.volumes[?(@.configMap.name=="app-config")]}{.name}{end}' 2>/dev/null)
[[ -n "$vol" ]] || bad "pod app has no volume pointing at ConfigMap app-config" 4
dir=""
while IFS='|' read -r path sub; do
    if [[ -n "$path" && -z "$sub" ]]; then dir=$path; break; fi
done < <(kubectl -n "$NS" get pod app \
           -o jsonpath="{range .spec.containers[0].volumeMounts[?(@.name==\"$vol\")]}{.mountPath}|{.subPath}{.subPathExpr}{\"\n\"}{end}" 2>/dev/null)
[[ -n "$dir" ]] || bad "volume $vol is mounted only through subPath: no file gets updates while the container runs" 4
deadline=$((SECONDS + WAIT)); file=""
while (( SECONDS < deadline )); do
    file=$(kubectl -n "$NS" exec app -- cat "$dir/greeting" 2>/dev/null)
    [[ "$file" == "$want" ]] && break
    sleep 2
done
[[ "$file" == "$want" ]] || bad "$dir/greeting is '${file}', ConfigMap has '$want'" 4
ok "volume $vol mounted as a whole directory at $dir, file matches the ConfigMap"

printf 'checks=%d\n' "$checks"
exit 0
