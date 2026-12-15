#!/usr/bin/env bash
# Self-check for the ingress-controller lab: is Ingress <name> picked up by a
# running controller, and does a request with its Host reach pod web?
# Run it in the lab namespace.
#
#   validation/check.sh web     # Ingress web, host web.example
#   validation/check.sh shop    # Ingress shop, host shop.example
#
# Prints one OK line per passing check. At the first check that does not pass
# it prints NOT YET with hint lines and exits non-zero:
#   1  the Ingress does not exist
#   2  no running controller picks it up (IngressClass, controller, status)
#   3  picked up, but a request with its Host does not reach pod web
set -uo pipefail
name=${1:?usage: check.sh <ingress name: web or shop>}
CONTROLLER=traefik.io/ingress-controller

# notyet <message> <hint>...  (the caller exits with the code of the check)
notyet() {
    echo "NOT YET  $1"; shift
    for h in "$@"; do echo "hint     $h"; done
}

ns=$(kubectl get ingress "$name" -o jsonpath='{.metadata.namespace}' 2>/dev/null)
[[ -n "$ns" ]] || {
    notyet "there is no Ingress $name in this namespace" \
        "kubectl apply -f manifests/ingress-$name.yaml"
    exit 1
}
cls=$(kubectl get ingress "$name" -o jsonpath='{.spec.ingressClassName}')
host=$(kubectl get ingress "$name" -o jsonpath='{.spec.rules[0].host}')
echo "OK       Ingress $name exists (class ${cls:-<none>}, host $host)"

# The class name is only a reference: a controller picks up an Ingress when the
# IngressClass it names carries the controller's own spec.controller string.
classes=$(kubectl get ingressclass -o jsonpath='{range .items[*]}{.metadata.name}{" "}{end}')
classes=${classes% }
[[ -n "$classes" ]] || {
    notyet "the cluster has no IngressClass, so no controller picks up Ingress $name" \
        "install an Ingress controller with its IngressClass: kubectl apply -f manifests/traefik.yaml"
    exit 2
}
[[ -n "$cls" ]] || {
    notyet "Ingress $name has no ingressClassName" \
        "classes in this cluster: $classes (kubectl get ingressclass)" \
        "set spec.ingressClassName to one of them"
    exit 2
}
ctl=$(kubectl get ingressclass "$cls" -o jsonpath='{.spec.controller}' 2>/dev/null)
[[ -n "$ctl" ]] || {
    notyet "Ingress $name points to class '$cls', but no IngressClass has that name" \
        "classes in this cluster: $classes (kubectl get ingressclass)" \
        "point spec.ingressClassName to one of them; the Ingress need not be recreated"
    exit 2
}
[[ "$ctl" == "$CONTROLLER" ]] || {
    notyet "IngressClass $cls belongs to controller $ctl, which does not run here" \
        "use a class whose CONTROLLER is $CONTROLLER (kubectl get ingressclass)"
    exit 2
}
echo "OK       IngressClass $cls belongs to controller $ctl"

avail=$(kubectl -n ingress get deployment traefik -o jsonpath='{.status.availableReplicas}' 2>/dev/null)
(( ${avail:-0} >= 1 )) || {
    notyet "the controller (Deployment traefik in namespace ingress) is not running" \
        "kubectl apply -f manifests/traefik.yaml; kubectl get pods -n ingress"
    exit 2
}
echo "OK       controller ingress/traefik is running"

# Traefik writes the address a few seconds after it sees the Ingress: retry.
addr=""
for _ in $(seq 15); do
    addr=$(kubectl get ingress "$name" -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
    [[ -n "$addr" ]] && break
    sleep 1
done
[[ -n "$addr" ]] || {
    notyet "Ingress $name has no ADDRESS: the controller has not written its status" \
        "wait a few seconds and run again; if it stays empty: kubectl logs -n ingress deploy/traefik"
    exit 2
}
echo "OK       Ingress $name has ADDRESS $addr, written by the controller"

# Send a request with the Ingress host from inside the controller pod, and
# check the answer comes from pod web of this namespace. Retry while the
# controller builds its routing rule.
body=""
for _ in $(seq 20); do
    body=$(kubectl -n ingress exec deploy/traefik -- \
           wget -qO- -T 3 --header "Host: $host" http://127.0.0.1:8000/ 2>&1)
    [[ "$body" == *"namespace=$ns"* ]] && break
    sleep 1
done
[[ "$body" == *"namespace=$ns"* ]] || {
    notyet "Host: $host through Traefik does not reach pod web: ${body%%$'\n'*}" \
        "kubectl logs -n ingress deploy/traefik, then check the backend Service name and port"
    exit 3
}
pod=$(sed -n 's/.*pod=\([^ ]*\).*/\1/p' <<<"$body")
echo "OK       Host: $host through Traefik reaches pod $pod"
exit 0
