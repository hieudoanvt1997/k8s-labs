#!/usr/bin/env bash
# Self-check for the probes lab: how many times did kubelet restart the
# container of the web pod, and does its liveness probe pass now?
#
#   validation/check.sh 0     # right after the lab is set up
#   validation/check.sh 1     # after kubelet restarted the container once
#
# Three checks: the restartCount of the one pod of web, the latest liveness
# probe request in the nginx log, the probe in the Deployment. Prints one OK or
# NOT YET line per check, a hint under each NOT YET, and exits non-zero until
# all pass: 1 restart count, 2 latest probe, 3 probe path.
set -uo pipefail
usage="usage: check.sh <restarts> [namespace]"
want=${1:?$usage}
[[ "$want" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 9; }
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

# 1 - one pod of web that is not being deleted (after a rollout the old pod
# lingers for a moment: ignore it), with the expected restartCount.
fmt='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
fmt+='{.status.containerStatuses[0].restartCount}{"\n"}{end}'
pods=$(k get pods -l app=web -o jsonpath="$fmt" 2>/dev/null | awk -F/ '$2 == ""')
if [[ $(grep -c . <<<"$pods") != 1 ]]; then
    echo "NOT YET  expected one pod of web, found $(grep -c . <<<"$pods")"
    echo "hint     kubectl rollout status deploy/web"
    exit 1
fi
pod=${pods%%/*}
got=${pods##*/}
if [[ "$got" != "$want" ]]; then
    echo "NOT YET  pod $pod: restartCount=$got, expected $want"
    echo "hint     kubectl get events --field-selector involvedObject.name=$pod"
    exit 1
fi
echo "OK       pod $pod: restartCount=$got"

# 2 - the latest probe request that nginx logged in the current container.
# A container that just started logs its first probe after initialDelaySeconds:
# retry for a few seconds.
last=""
for _ in $(seq 10); do
    last=$(k logs "$pod" 2>/dev/null | grep 'kube-probe/' | tail -n 1)
    [[ -n "$last" ]] && break
    sleep 1
done
status=$(awk '{print $4}' <<<"$last")
if [[ "$status" != "200" ]]; then
    echo "NOT YET  latest liveness probe got ${status:-nothing}: ${last:-<no probe yet>}"
    echo "hint     kubectl logs $pod --tail=3"
    exit 2
fi
echo "OK       latest liveness probe got 200: $last"

# 3 - the probe in the Deployment calls the endpoint that reports app health.
lp='{.spec.template.spec.containers[0].livenessProbe.httpGet.path}'
lp+=':{.spec.template.spec.containers[0].livenessProbe.httpGet.port}'
probe=$(k get deploy/web -o jsonpath="$lp" 2>/dev/null)
if [[ "$probe" != "/healthz:80" ]]; then
    echo "NOT YET  Deployment web: liveness probe calls ${probe:-nothing}"
    echo "hint     the app reports its health on /healthz, port 80"
    exit 3
fi
echo "OK       Deployment web: liveness probe calls /healthz on port 80"
