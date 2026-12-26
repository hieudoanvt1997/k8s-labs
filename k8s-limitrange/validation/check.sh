#!/usr/bin/env bash
# Self-check for the LimitRange lab. Run it in the lab namespace.
#
#   validation/check.sh defaults   # the namespace has a LimitRange with
#                                  # defaults, and every pod of Deployment web
#                                  # carries them
#   validation/check.sh api        # ... and pod api runs with requests.cpu
#                                  # 300m and a limit it can live with
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits:
# 1 no LimitRange with defaults, 2 a new pod without resources gets no
# defaults, 3 a web pod has no requests, 4 pod api is missing or wrong.
set -uo pipefail
usage="usage: check.sh <defaults|api>"
want=${1:?$usage}
case "$want" in
    defaults|api) ;;
    *) echo "$usage" >&2; exit 9 ;;
esac

# 1. A LimitRange gives containers a default request and limit.
fmt='{range .items[*]}{.metadata.name} {.spec.limits[?(@.type=="Container")].defaultRequest.cpu}'
fmt+=' {.spec.limits[?(@.type=="Container")].default.cpu}{"\n"}{end}'
read -r lr dreq dlim < <(kubectl get limitrange -o jsonpath="$fmt" 2>/dev/null \
    | awk 'NF == 3' | head -n 1)
if [[ -z "${lr:-}" ]]; then
    echo "NOT YET  no LimitRange gives containers a default request and limit"
    echo "hint     kubectl apply -f manifests/limitrange.yaml"
    exit 1
fi
echo "OK       LimitRange $lr: defaultRequest cpu=$dreq, default cpu=$dlim"

# 2. A new pod without resources gets the defaults. --dry-run=server runs the
#    whole create path and stores nothing. Retried a few times: a LimitRange
#    applied a second ago may not be seen at once.
probe() {
    kubectl create --dry-run=server -f - \
        -o jsonpath='{.spec.containers[0].resources.requests.cpu} {.spec.containers[0].resources.limits.cpu}' \
        2>&1 <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: limitrange-check-probe
spec:
  containers:
    - name: probe
      image: nginx@sha256:c15da6c91de8d2f436196f3a768483ad32c258ed4e1beb3d367a27ed67253e66
EOF
}
preq=""; plim=""
for _ in $(seq 5); do
    read -r preq plim <<<"$(probe)"
    [[ "$preq" == "$dreq" && "$plim" == "$dlim" ]] && break
    sleep 1
done
if [[ "$preq" != "$dreq" || "$plim" != "$dlim" ]]; then
    echo "NOT YET  a new pod without resources gets requests.cpu='$preq' limits.cpu='$plim'"
    echo "hint     kubectl describe limitrange $lr"
    exit 2
fi
echo "OK       a new pod without resources gets requests.cpu=$preq, limits.cpu=$plim"

# 3. Every pod of Deployment web carries requests. Pods being deleted (an old
#    pod lingers right after a rollout restart) are ignored.
fmt='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
fmt+='{.spec.containers[0].resources.requests.cpu}{"\n"}{end}'
pods=$(kubectl get pods -l app=web -o jsonpath="$fmt" 2>/dev/null | awk -F/ '$2 == ""')
empty=$(awk -F/ '$3 == "" {print $1}' <<<"$pods" | paste -sd' ')
if [[ -z "$pods" ]]; then
    echo "NOT YET  Deployment web has no pods"
    echo "hint     kubectl apply -f manifests/web.yaml"
    exit 3
fi
if [[ -n "$empty" ]]; then
    echo "NOT YET  pod $empty has no requests.cpu: it was created before the LimitRange"
    echo "hint     a LimitRange only fills in a pod when the pod is created;"
    echo "hint     kubectl rollout restart deployment web"
    exit 3
fi
echo "OK       every web pod carries requests.cpu=$(awk -F/ 'NR == 1 {print $3}' <<<"$pods")"

[[ "$want" == defaults ]] && exit 0

# 4. Pod api runs with the 300m it asks for, and a limit at least that high.
kubectl wait pod/api --for=condition=Ready --timeout=60s >/dev/null 2>&1
fmt='{.spec.containers[0].resources.requests.cpu} {.spec.containers[0].resources.limits.cpu}'
fmt+=' {.status.containerStatuses[0].ready}'
read -r areq alim aready < <(kubectl get pod api -o jsonpath="$fmt" 2>/dev/null; echo)
if [[ -z "${areq:-}" ]]; then
    echo "NOT YET  pod api does not exist"
    echo "hint     with no limit of its own, api gets limits.cpu=$dlim from the LimitRange,"
    echo "hint     below its request; declare limits.cpu in manifests/api.yaml, then apply it"
    exit 4
fi
if [[ "$areq" != 300m ]]; then
    echo "NOT YET  pod api has requests.cpu=$areq, the task keeps 300m"
    echo "hint     kubectl delete pod api, set requests.cpu back to 300m, apply again"
    exit 4
fi
if [[ "$aready" != true ]]; then
    echo "NOT YET  pod api is not Ready"
    echo "hint     kubectl describe pod api"
    exit 4
fi
echo "OK       pod api is Ready with requests.cpu=$areq, limits.cpu=$alim"
