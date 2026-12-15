#!/usr/bin/env bash
# Check for the k8s-statefulset-identity lesson, in the end state of the lesson:
# StatefulSet web with 2 replicas, headless Service web, pod web-0 uses PVC
# data-web-0, and the name web-0.web resolves to the current IP of pod web-0.
#
#   0  all checks pass
#   1  StatefulSet web does not have 2 Ready replicas
#   2  pod web-0 does not use PVC data-web-0, or that PVC is not Bound: the data
#      does not follow the pod name
#   3  no Service web, or Service web is not headless (it has a ClusterIP)
#   4  from pod client, the name web-0.web does not resolve to the IP of web-0
#   9  tool error
#
# Usage: statefulset-identity.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 3: Service web must exist and be headless. Check the clusterIP field directly
# rather than inferring from DNS: CoreDNS has a branch that answers
# <pod>.<service> even for a regular Service, so working DNS does not prove the
# Service is the right kind.
cip=$(k get service web -o jsonpath='{.spec.clusterIP}' 2>/dev/null) \
    || bad "no Service web" 3
[[ "$cip" == "None" ]] || bad "Service web is not headless (clusterIP=$cip)" 3
ok "Service web is headless (clusterIP=None)"

# 2: pod web-0 must use PVC data-web-0 and that PVC must be Bound.
deadline=$((SECONDS + WAIT)); claim=""; found=0
while (( SECONDS < deadline )); do
    if k get pod web-0 >/dev/null 2>&1; then
        found=1
        claim=$(k get pod web-0 -o jsonpath='{.spec.volumes[?(@.name=="data")].persistentVolumeClaim.claimName}' 2>/dev/null)
        break
    fi
    sleep 2
done
(( found )) || bad "no pod web-0 after ${WAIT}s" 1
[[ "$claim" == "data-web-0" ]] || bad "volume data of web-0 is not PVC data-web-0 (claim='$claim')" 2
phase=""
while (( SECONDS < deadline )); do
    phase=$(k get pvc data-web-0 -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == "Bound" ]] && break
    sleep 2
done
[[ "$phase" == "Bound" ]] || bad "PVC data-web-0 is not Bound (phase='$phase')" 2
ok "web-0 uses PVC data-web-0, Bound"

# 1: StatefulSet has 2 Ready replicas, seen on 3 polls in a row so a pod that
# turns Ready and then fails right away is not counted.
ready=0; streak=0
while (( SECONDS < deadline )); do
    ready=$(k get statefulset web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    if [[ "$ready" == "2" ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
(( streak >= 3 )) || bad "StatefulSet web has only $ready/2 Ready replicas" 1
ok "StatefulSet web 2/2 Ready"

# 4: the name web-0.web must resolve to the current IP of pod web-0. Retry
# because CoreDNS may keep a negative answer in its cache for up to 30 seconds.
deadline=$((SECONDS + WAIT)); dns=""; ip=""
while (( SECONDS < deadline )); do
    ip=$(k get pod web-0 -o jsonpath='{.status.podIP}' 2>/dev/null)
    dns=$(k exec client -- getent ahostsv4 web-0.web 2>/dev/null | awk 'NR==1 {print $1}')
    [[ -n "$ip" && "$dns" == "$ip" ]] && break
    sleep 2
done
[[ -n "$ip" && "$dns" == "$ip" ]] || bad "web-0.web resolves to '$dns', the IP of web-0 is '$ip'" 4
ok "web-0.web resolves to the IP of pod web-0"

printf 'checks=%d\n' "$checks"
exit 0
