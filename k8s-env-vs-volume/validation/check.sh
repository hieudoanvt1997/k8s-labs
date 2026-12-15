#!/usr/bin/env bash
# Self-check for the env-vs-volume lab: does container app see the value you
# expect in all three places it reads key greeting of ConfigMap app-config?
#
#   validation/check.sh v1     # right after the lab is set up
#   validation/check.sh v2     # after kubectl apply -f manifests/app-config-v2.yaml
#
# Prints one OK or NOT YET line per check, a hint under each NOT YET, and exits
# non-zero until all checks pass.
set -uo pipefail
want=${1:?usage: check.sh <value> [namespace]}
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

cm=$(k get configmap app-config -o jsonpath='{.data.greeting}' 2>/dev/null)
if [[ "$cm" != "$want" ]]; then
    echo "NOT YET  ConfigMap app-config has greeting=${cm:-<none>}, expected $want"
    echo "hint     kubectl apply -f manifests/app-config-$want.yaml"
    exit 1
fi
echo "OK       ConfigMap app-config has greeting=$want"

fail=0
vol=$(k exec app -- cat /config/greeting 2>/dev/null)
if [[ "$vol" == "$want" ]]; then
    echo "OK       volume file /config/greeting is $want"
else
    echo "NOT YET  volume file /config/greeting is ${vol:-<none>}"
    echo "hint     kubelet rewrites the volume on its next sync of the pod: wait, run again"
    fail=1
fi

env=$(k exec app -- printenv GREETING 2>/dev/null)
if [[ "$env" == "$want" ]]; then
    echo "OK       env GREETING is $want"
else
    echo "NOT YET  env GREETING is ${env:-<none>}"
    echo "hint     env is set only when a container is created: kubectl exec app -- touch /tmp/stop"
    fail=1
fi

sub=$(k exec app -- cat /etc/app/greeting 2>/dev/null)
if [[ "$sub" == "$want" ]]; then
    echo "OK       subPath file /etc/app/greeting is $want"
else
    echo "NOT YET  subPath file /etc/app/greeting is ${sub:-<none>}"
    echo "hint     subPath is bound only when a container is created: same as for env"
    fail=1
fi

(( fail )) && exit 2
exit 0
