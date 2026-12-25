#!/usr/bin/env bash
# Grader for the k8s-graceful-shutdown lab, at the end state of the lab:
# Deployment web delays the stop signal with a preStop sleep, leaves enough of
# the grace period for the requests in flight, and a deleted pod of web keeps
# answering while it is taken out of Service web.
#
#   0  all checks pass
#   1  Deployment web has no preStop hook: kubelet sends the stop signal as
#      soon as a pod is deleted, while Service web still sends it requests
#   2  terminationGracePeriodSeconds leaves less than 25 s after the preStop
#      sleep, so a long request (/slow, ~20 s) is cut by SIGKILL
#   3  a deleted pod stops answering 3 s after the delete, before Service web
#      has stopped sending it requests on every node (the preStop hook does not
#      delay the stop signal, e.g. it fails)
#   9  tooling error
#
# Usage: shutdown.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

deadline=$((SECONDS + WAIT))
until k get deploy/web >/dev/null 2>&1; do
    (( SECONDS < deadline )) || bad "Deployment web not found" 9
    sleep 2
done
spec='{.spec.template.spec'

# 1 - a preStop hook exists at all.
hook=$(k get deploy/web -o jsonpath="$spec.containers[0].lifecycle.preStop}")
[[ -n "$hook" ]] || bad "Deployment web has no preStop hook: the stop signal comes at once" 1
ok "Deployment web has a preStop hook: $hook"

# 2 - the grace period covers the preStop sleep plus the longest request.
pre=$(k get deploy/web -o jsonpath="$spec.containers[0].lifecycle.preStop.sleep.seconds}")
grace=$(k get deploy/web -o jsonpath="$spec.terminationGracePeriodSeconds}")
pre=${pre:-0}; grace=${grace:-30}; left=$((grace - pre))
(( left >= 25 )) \
    || bad "terminationGracePeriodSeconds $grace leaves ${left}s after a preStop sleep of ${pre}s" 2
ok "terminationGracePeriodSeconds $grace leaves ${left}s after the preStop sleep"

# 3 - behaviour: delete one pod; 3 s later it must still answer (through the
# API server proxy, no client pod needed), while its endpoint is terminating.
k rollout status deploy/web --timeout="${WAIT}s" >/dev/null 2>&1 \
    || bad "Deployment web is not available after ${WAIT}s" 9
fmt='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}{"\n"}{end}'
pod=$(k get pods -l app=web -o jsonpath="$fmt" | awk -F/ '$2 == "" {print $1; exit}')
[[ -n "$pod" ]] || bad "no pod of web that is not being deleted" 9
k delete pod "$pod" --wait=false >/dev/null || bad "cannot delete pod $pod" 9
sleep 3
answer=$(kubectl get --raw "/api/v1/namespaces/$NS/pods/$pod:80/proxy/" 2>/dev/null)
[[ "$answer" == "$pod"* ]] \
    || bad "pod $pod stopped answering 3s after the delete, before it left Service web" 3
ep='{range .items[*].endpoints[*]}{.targetRef.name} {.conditions.terminating}{"\n"}{end}'
state=$(k get endpointslice -l kubernetes.io/service-name=web -o jsonpath="$ep" \
    | awk -v p="$pod" '$1 == p {print $2}')
ok "pod $pod still answers 3s after the delete (EndpointSlice terminating=${state:-gone})"

printf 'checks=%d\n' "$checks"
exit 0
