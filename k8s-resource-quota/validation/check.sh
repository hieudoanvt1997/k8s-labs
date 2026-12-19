#!/usr/bin/env bash
# Self-check for the ResourceQuota + LimitRange lab. Run it in the lab namespace.
#
#   validation/check.sh ceiling   # the namespace has a ceiling, and a new pod
#                                 # that declares no resources is still accepted
#   validation/check.sh web       # ... and the pods of Deployment web were
#                                 # recreated, so they carry the defaults too
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits:
# 1 no ResourceQuota, 2 no LimitRange defaults, 3 a pod without resources is
# rejected, 4 the web pods have no requests yet.
set -uo pipefail
usage="usage: check.sh <ceiling|web>"
want=${1:?$usage}
case "$want" in
    ceiling|web) ;;
    *) echo "$usage" >&2; exit 9 ;;
esac

# 1. A ResourceQuota caps requests.cpu for the whole namespace.
hard=$(kubectl get resourcequota team-quota -o jsonpath='{.spec.hard.requests\.cpu}' 2>/dev/null)
if [[ -z "$hard" ]]; then
    echo "NOT YET  no ResourceQuota team-quota: the namespace has no ceiling"
    echo "hint     kubectl apply -f manifests/quota-only.yaml"
    exit 1
fi
echo "OK       ResourceQuota team-quota caps requests.cpu at $hard for the namespace"

# 2. A LimitRange gives containers a default request and limit.
defaults='{range .items[*]}{.metadata.name} {.spec.limits[?(@.type=="Container")].defaultRequest.cpu}'
defaults+=' {.spec.limits[?(@.type=="Container")].default.cpu}{"\n"}{end}'
read -r lr dreq dlim < <(kubectl get limitrange -o jsonpath="$defaults" 2>/dev/null \
    | awk 'NF == 3' | head -n 1)
if [[ -z "${lr:-}" ]]; then
    echo "NOT YET  no LimitRange gives containers a default request and limit"
    echo "hint     with the quota in place every new pod must declare requests and limits;"
    echo "hint     kubectl apply -f manifests/limitrange.yaml"
    exit 2
fi
echo "OK       LimitRange $lr fills in requests.cpu=$dreq and limits.cpu=$dlim"

# 3. A new pod without resources passes admission. --dry-run=server runs every
#    admission step, the quota included, and stores nothing. Retried a few
#    times: a LimitRange applied a second ago may not be seen at once.
probe() {
    kubectl create --dry-run=server -f - \
        -o jsonpath='{.spec.containers[0].resources.requests.cpu} {.spec.containers[0].resources.limits.cpu}' \
        2>&1 <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: quota-check-probe
spec:
  containers:
    - name: probe
      image: nginx@sha256:c15da6c91de8d2f436196f3a768483ad32c258ed4e1beb3d367a27ed67253e66
EOF
}
for _ in $(seq 5); do
    out=$(probe); rc=$?
    (( rc == 0 )) && break
    sleep 1
done
if (( rc != 0 )); then
    echo "NOT YET  a new pod that declares no resources is rejected:"
    echo "         ${out#*forbidden: }"
    echo "hint     check the defaults and max of the LimitRange against the quota:"
    echo "hint     kubectl describe limitrange; kubectl describe resourcequota team-quota"
    exit 3
fi
read -r preq plim <<<"$out"
echo "OK       a new pod without resources is accepted with requests.cpu=$preq, limits.cpu=$plim"

[[ "$want" == ceiling ]] && exit 0

# 4. Both web pods were created after the LimitRange: Ready, with requests.
# Pods being deleted (an old pod lingers after a rollout restart) are ignored,
# and the state must hold on 3 polls in a row: nginx has no readinessProbe, so
# a container counts as ready the moment it starts.
fmt='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
fmt+='{.status.containerStatuses[0].ready}/{.spec.containers[0].resources.requests.cpu}{"\n"}{end}'
pods=""; streak=0
for _ in $(seq 30); do
    pods=$(kubectl get pods -l app=web -o jsonpath="$fmt" 2>/dev/null | awk -F/ '$2 == ""')
    good=$(awk -F/ '$3 == "true" && $4 != ""' <<<"$pods" | grep -c .)
    if [[ $(grep -c . <<<"$pods") == 2 && "$good" == 2 ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
if (( streak < 3 )); then
    empty=$(awk -F/ '$4 == ""' <<<"$pods" | grep -c .)
    if (( empty > 0 )); then
        echo "NOT YET  $empty web pod(s) have no requests.cpu: created before the LimitRange"
        echo "hint     a LimitRange only fills in pods when they are created; recreate them:"
        echo "hint     kubectl rollout restart deployment web"
    else
        echo "NOT YET  Deployment web does not have 2 Ready pods with requests yet"
        echo "hint     kubectl rollout status deployment web"
    fi
    exit 4
fi
wreq=$(awk -F/ 'NR == 1 {print $4}' <<<"$pods")
echo "OK       both web pods are Ready with requests.cpu=$wreq from the LimitRange"
used=$(kubectl get resourcequota team-quota -o jsonpath='{.status.used.requests\.cpu}')
echo "OK       ResourceQuota team-quota counts requests.cpu=$used of $hard"
