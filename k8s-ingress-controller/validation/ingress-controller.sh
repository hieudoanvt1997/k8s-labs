#!/usr/bin/env bash
# Three checks for lesson k8s-ingress-controller.
#
#   0  all three checks pass
#   1  Deployment `web` is not Available: no pod for the Ingress to route to
#   2  Ingress `web` is not picked up by any controller: its class does not
#      point at an IngressClass with spec.controller=traefik.io/ingress-controller,
#      or status.loadBalancer is still empty after the wait
#   3  the Ingress is picked up, but a request with its Host does not reach pod
#      `web` of this namespace (wrong backend name/port, rule not built)
#   9  tool error or controller missing (ingress/traefik)
#
# Usage: ingress-controller.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
CONTROLLER=traefik.io/ingress-controller
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9
kubectl -n ingress get deploy traefik >/dev/null 2>&1 || bad "no Deployment ingress/traefik" 9

# 1 - web is Available. Read the Deployment condition, not the pod phase: a pod
# can be Running with a failing readiness probe while the Deployment is not
# Available.
kubectl -n "$NS" wait --for=condition=Available deploy/web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment web in $NS is not Available after ${WAIT}s" 1
ok "Deployment web Available"

# 2 - does a controller pick up Ingress `web`? Two independent proofs:
#   a) the class in the Ingress must name an IngressClass that carries Traefik's
#      spec.controller (Traefik matches that string, not the class name)
#   b) status.loadBalancer has an address: Traefik writes status only for the
#      Ingress objects it picks up
cls=$(kubectl -n "$NS" get ingress web -o jsonpath='{.spec.ingressClassName}' 2>/dev/null) \
  || bad "no Ingress web in $NS" 2
ctl=""
[[ -n "$cls" ]] && ctl=$(kubectl get ingressclass "$cls" -o jsonpath='{.spec.controller}' 2>/dev/null)
[[ "$ctl" == "$CONTROLLER" ]] \
  || bad "Ingress web declares class '${cls:-empty}', that IngressClass has controller '${ctl:-does not exist}', not $CONTROLLER" 2

deadline=$((SECONDS + WAIT)); addr=""
while (( SECONDS < deadline )); do
    addr=$(kubectl -n "$NS" get ingress web -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)
    [[ -n "$addr" ]] && break
    sleep 2
done
[[ -n "$addr" ]] || bad "status.loadBalancer of Ingress web is still empty after ${WAIT}s: no controller picked it up" 2
ok "Ingress web picked up by controller $CONTROLLER (status has an address)"

# 3 - a request with the Ingress Host must reach pod web OF THIS NAMESPACE.
# Compare the response body, not just the 200: an Ingress in another namespace
# may use the same host. Call from inside the controller pod so the check does
# not depend on any pod of the lesson.
host=$(kubectl -n "$NS" get ingress web -o jsonpath='{.spec.rules[0].host}' 2>/dev/null)
deadline=$((SECONDS + WAIT)); body=""
while (( SECONDS < deadline )); do
    body=$(kubectl -n ingress exec deploy/traefik -- \
             wget -qO- -T 3 --header "Host: $host" http://127.0.0.1:8000/ 2>/dev/null)
    [[ "$body" == *"namespace=$NS"* ]] && break
    sleep 2
done
[[ "$body" == *"namespace=$NS"* ]] \
  || bad "Host: $host through Traefik does not reach web in $NS (response: '${body:-none}')" 3
ok "Host: $host through Traefik reaches pod web in $NS"

printf 'checks=%d\n' "$checks"
exit 0
