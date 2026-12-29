#!/usr/bin/env bash
# Grader for the k8s-helm-basics lesson. It checks release web after the
# exercise (message v3 rolled out the right way) and tells apart how far it got.
#
#   0  the newest revision of release web is deployed, Deployment web has
#      rolled out, and the app answers v3
#   1  release web has no revision, or its newest revision is not deployed
#                                         -> negative/release-failed.yaml
#   2  Deployment web has not rolled out (a pod of the newest template is
#      not ready, e.g. Pending because its memory request fits no node)
#                                         -> negative/pod-pending.yaml
#   3  the app does not answer v3
#                                         -> negative/old-message.yaml
#   9  tool error, or Deployment web does not exist
#
# Only kubectl is used: the release is read from the labels of the Secrets
# helm stores, one per revision (sh.helm.release.v1.web.v<revision>).
#
# Usage: helm.sh <namespace> [wait_seconds]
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
kubectl -n "$NS" wait deployment/web --for=create --timeout=30s >/dev/null 2>&1 \
  || bad "Deployment web does not exist" 9

jp='{range .items[*]}{.metadata.labels.version} {.metadata.labels.status}{"\n"}{end}'
newest=$(kubectl -n "$NS" get secrets -l owner=helm,name=web -o jsonpath="$jp" \
           | sort -n | tail -n 1)
[[ -n $newest ]] || bad "release web has no revision" 1
read -r rev status <<<"$newest"
[[ $status == deployed ]] || bad "newest revision $rev of release web is $status" 1
ok "newest revision $rev of release web is deployed"

kubectl -n "$NS" rollout status deployment/web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment web has not rolled out after ${WAIT}s" 2
replicas=$(kubectl -n "$NS" get deployment web -o jsonpath='{.spec.replicas}')
for _ in $(seq 1 30); do
    [[ $(kubectl -n "$NS" get pods -l app=web -o name | wc -l) == "$replicas" ]] && break
    sleep 1
done
ok "Deployment web has rolled out"

page=""
for _ in $(seq 1 10); do
    page=$(kubectl -n "$NS" exec deploy/web -- \
             wget -q -T 2 -O - http://127.0.0.1:8080/ 2>/dev/null)
    [[ -n $page ]] && break
    sleep 1
done
[[ $page == v3 ]] || bad "the app answers '${page:-nothing}', not v3" 3
ok "the app answers v3"
echo "checks=$checks"
