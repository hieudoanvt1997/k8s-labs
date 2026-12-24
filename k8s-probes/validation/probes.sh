#!/usr/bin/env bash
# Grader for the k8s-probes lab, at the end state of the lab: Deployment web
# runs one nginx pod whose liveness probe calls /healthz on port 80, and the
# probe passes, so kubelet does not restart the container.
#
#   0  all checks pass
#   1  Deployment web has no HTTP liveness probe (a stuck app is never restarted)
#   2  the container keeps restarting, or the latest liveness probe did not get
#      200 (the probe calls a path the app does not serve, e.g. /health)
#   3  the liveness probe passes but does not call /healthz on port 80 (it calls
#      a path that answers 200 even while the app reports itself unhealthy)
#   9  tooling error
#
# Usage: probes.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1 - the Deployment must declare an HTTP liveness probe at all.
deadline=$((SECONDS + WAIT)); path=""
while (( SECONDS < deadline )); do
    k get deploy/web >/dev/null 2>&1 && break
    sleep 2
done
k get deploy/web >/dev/null 2>&1 || bad "Deployment web not found" 9
lp='{.spec.template.spec.containers[0].livenessProbe.httpGet.path}'
path=$(k get deploy/web -o jsonpath="$lp" 2>/dev/null)
[[ -n "$path" ]] || bad "Deployment web has no HTTP liveness probe" 1
ok "Deployment web has an HTTP liveness probe on $path"

# 2 - one running pod (not being deleted) whose restartCount does not move for
# longer than initialDelaySeconds + periodSeconds x failureThreshold, and whose
# latest probe request, as logged by nginx, got 200.
fmt='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
fmt+='{.status.containerStatuses[0].started}{"\n"}{end}'
deadline=$((SECONDS + WAIT)); pod=""
while (( SECONDS < deadline )); do
    cur=$(k get pods -l app=web -o jsonpath="$fmt" 2>/dev/null | awk -F/ '$2 == "" && $3 == "true"')
    if [[ $(grep -c . <<<"$cur") == 1 ]]; then pod=${cur%%/*}; break; fi
    sleep 2
done
[[ -n "$pod" ]] || bad "no single running pod of web after ${WAIT}s" 9
rc='{.status.containerStatuses[0].restartCount}'
r0=$(k get pod "$pod" -o jsonpath="$rc" 2>/dev/null)
sleep 16
r1=$(k get pod "$pod" -o jsonpath="$rc" 2>/dev/null)
[[ -n "$r0" && "$r0" == "$r1" ]] || bad "kubelet restarted the container of $pod (restartCount $r0 -> $r1)" 2
last=$(k logs "$pod" 2>/dev/null | grep 'kube-probe/' | tail -n 1)
status=$(awk '{print $4}' <<<"$last")
[[ "$status" == "200" ]] || bad "latest liveness probe of $pod got '${status:-nothing}': $last" 2
ok "no restart in 16s, latest liveness probe got 200"

# 3 - the probe must call the endpoint that reports the health of the app.
port=$(k get deploy/web -o jsonpath='{.spec.template.spec.containers[0].livenessProbe.httpGet.port}')
[[ "$path" == "/healthz" && "$port" == "80" ]] \
    || bad "the liveness probe calls $path on port $port, the app reports its health on /healthz:80" 3
ok "the liveness probe calls /healthz on port 80"

printf 'checks=%d\n' "$checks"
exit 0
