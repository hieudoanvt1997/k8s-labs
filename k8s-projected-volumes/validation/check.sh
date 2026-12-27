#!/usr/bin/env bash
# Self-check for the projected volumes lab. Run it in the lab namespace.
#
#   validation/check.sh <pod> <track>
#
# Checks, in order, what the app in <pod> sees of its own label track, and
# stops at the first check that is not done yet:
#   1  the pod has a downwardAPI file /etc/podinfo/labels
#   2  that file shows track="<track>" (the kubelet rewrites it after a label
#      change, so this check waits a few seconds)
#   3  the environment variable TRACK of the container is <track>
# Prints one OK line per check passed, or NOT YET with hints, and exits with
# the number of the check that failed (0 when all pass, 9 usage or no pod).
set -uo pipefail
usage="usage: check.sh <pod> <track>"
pod=${1:?$usage}
want=${2:?$usage}

if ! kubectl wait pod/"$pod" --for=condition=Ready --timeout=30s >/dev/null 2>&1; then
    echo "NOT YET  pod $pod does not exist or is not Ready"
    echo "hint     kubectl apply -f manifests/$pod.yaml"
    exit 9
fi

# Check 1: a downwardAPI volume mounted at /etc/podinfo with the labels.
if ! kubectl exec "$pod" -- test -f /etc/podinfo/labels 2>/dev/null; then
    echo "NOT YET  pod $pod has no file /etc/podinfo/labels"
    echo "hint     add a downwardAPI volume with fieldPath metadata.labels,"
    echo "hint     mounted at /etc/podinfo (see manifests/web.yaml); the volumes"
    echo "hint     of a pod cannot change, so delete the pod and apply it again"
    exit 1
fi
echo "OK       pod $pod has /etc/podinfo/labels"

# Check 2: the file follows the labels of the pod, with some delay.
seen=""
for _ in $(seq 1 10); do
    seen=$(kubectl exec "$pod" -- grep '^track=' /etc/podinfo/labels 2>/dev/null)
    [[ $seen == "track=\"$want\"" ]] && break
    sleep 1
done
if [[ $seen != "track=\"$want\"" ]]; then
    echo "NOT YET  /etc/podinfo/labels shows ${seen:-no track label}, not track=\"$want\""
    echo "hint     kubectl label pod $pod track=$want --overwrite"
    echo "hint     the kubelet rewrites the file a few seconds later"
    exit 2
fi
echo "OK       /etc/podinfo/labels shows track=\"$want\""

# Check 3: the environment variable was filled in when the container started.
env=$(kubectl exec "$pod" -- printenv TRACK 2>/dev/null)
if [[ $env != "$want" ]]; then
    echo "NOT YET  TRACK is ${env:-empty}, not $want"
    echo "hint     the kubelet sets TRACK only when it creates the container;"
    echo "hint     a pod created with label track=$want gets TRACK=$want"
    exit 3
fi
echo "OK       TRACK is $want"
