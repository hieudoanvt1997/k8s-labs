#!/usr/bin/env bash
# Grader for the k8s-kubectl-yaml lesson, in the end state of the lesson:
# pod `web` carries the labels of manifests/web-v2.yaml (the change made with
# kubectl edit was undone by kubectl apply, the label removed from the file is
# gone), kubectl apply keeps its record on the pod, and pod `api` runs with
# the port fixed after kubectl explain.
#
#   0  all checks pass
#   1  pod web is missing
#   2  the labels of pod web are not app=web,track=stable
#   3  pod web has no last-applied-configuration annotation
#   4  pod api is missing
#   5  pod api does not have containerPort 80 named http
#   6  pod api is not Ready
#   9  tool error
#
# Usage: kubectl-yaml.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  FAIL  missing namespace argument\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "kubectl not found in PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "cannot reach the cluster" 9

# 1: pod web exists.
k get pod web -o name >/dev/null 2>&1 || bad "pod web not found in namespace $NS" 1
ok "pod web exists in namespace $NS"

# 2: labels are exactly those of web-v2.yaml: no tier, track back to stable.
labels=$(k get pod web -o jsonpath='{.metadata.labels}')
[[ "$labels" == '{"app":"web","track":"stable"}' ]] \
    || bad "labels of pod web are $labels, expected app=web,track=stable" 2
ok "labels of pod web are app=web,track=stable"

# 3: kubectl apply left its record of the file on the pod.
record=$(k get pod web \
    -o jsonpath='{.metadata.annotations.kubectl\.kubernetes\.io/last-applied-configuration}')
[[ -n "$record" ]] || bad "pod web has no last-applied-configuration annotation" 3
ok "pod web has the last-applied-configuration annotation"

# 4: pod api exists (the fixed file was accepted).
k get pod api -o name >/dev/null 2>&1 || bad "pod api not found in namespace $NS" 4
ok "pod api exists"

# 5: the fixed port: containerPort 80 named http. Read the spec before waiting.
port=$(k get pod api -o jsonpath='{.spec.containers[0].ports[0].containerPort}')
name=$(k get pod api -o jsonpath='{.spec.containers[0].ports[0].name}')
[[ "$port" == "80" && "$name" == "http" ]] \
    || bad "pod api port: containerPort=${port:-none} name=${name:-none}" 5
ok "pod api has containerPort 80 named http"

# 6: the container started.
k wait pod/api --for=condition=Ready --timeout="${WAIT}s" >/dev/null 2>&1 \
    || bad "pod api is not Ready after ${WAIT}s" 6
ok "pod api is Ready"

printf 'checks=%d\n' "$checks"
exit 0
