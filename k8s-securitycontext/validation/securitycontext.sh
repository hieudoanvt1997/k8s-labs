#!/usr/bin/env bash
# Grader for the k8s-securitycontext lesson. It checks Deployment report, the
# app the reader fixes in the exercise, and tells apart how far the fix got.
#
#   0  report runs with no capability, as a non-root uid with runAsNonRoot,
#      on a read-only root filesystem, and still answers on port 8080
#   1  report has no available pod (e.g. runAsNonRoot on a root image with
#      no runAsUser, so the kubelet never starts it)
#                                         -> negative/report-no-user.yaml
#   2  the process of report holds capabilities
#                                         -> negative/report-keeps-caps.yaml
#   3  the process of report runs as root, or runAsNonRoot is not set
#                                         -> negative/report-root.yaml
#   4  the root filesystem is writable, or the app does not answer
#                                         -> negative/report-writable-root.yaml
#   9  tool error, or Deployment report does not exist
#
# Usage: securitycontext.sh <namespace> [wait_seconds]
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
kubectl -n "$NS" wait deployment/report --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "Deployment report does not exist" 9

kubectl -n "$NS" rollout status deployment/report --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment report has no available pod after ${WAIT}s" 1
for _ in $(seq 1 30); do
    [[ $(kubectl -n "$NS" get pods -l app=report -o name | wc -l) == 1 ]] && break
    sleep 1
done
ok "Deployment report is rolled out"

status=$(kubectl -n "$NS" exec deploy/report -- cat /proc/1/status) \
  || bad "cannot read /proc/1/status in report" 9
eff=$(awk '$1 == "CapEff:" {print $2}' <<<"$status")
bnd=$(awk '$1 == "CapBnd:" {print $2}' <<<"$status")
uid=$(awk '$1 == "Uid:" {print $2}' <<<"$status")

(( 16#$eff == 0 && 16#$bnd == 0 )) \
  || bad "the process of report holds capabilities (CapEff $eff, CapBnd $bnd)" 2
ok "the process of report holds no capability"

tpl='{.spec.template.spec'
jp="$tpl.containers[0].securityContext.runAsNonRoot}$tpl.securityContext.runAsNonRoot}"
nonroot=$(kubectl -n "$NS" get deployment report -o jsonpath="$jp")
[[ $uid != 0 && $nonroot == *true* ]] \
  || bad "report runs as uid $uid, runAsNonRoot: ${nonroot:-unset}" 3
ok "report runs as uid $uid with runAsNonRoot"

root=$(kubectl -n "$NS" exec deploy/report -- \
         awk '$2 == "/" {split($4, o, ","); print o[1]}' /proc/mounts)
[[ $root == ro ]] || bad "the root filesystem of report is ${root:-unknown}, not ro" 4
page=""
for _ in $(seq 1 10); do
    page=$(kubectl -n "$NS" exec deploy/report -- \
             wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
[[ -n $page ]] || bad "report does not answer on port 8080" 4
ok "report has a read-only root filesystem and answers: $page"
echo "checks=$checks"
