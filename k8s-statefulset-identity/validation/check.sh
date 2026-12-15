#!/usr/bin/env bash
# Self-check for the statefulset-identity lab: after StatefulSet web re-creates a
# pod, can other pods still reach it by name, and does it still have its data?
#
#   validation/check.sh web-0     # the goal of the lab
#   validation/check.sh web-1     # the exercise
#
# Prints one OK or NOT YET line per check, a hint under each NOT YET, and stops
# at the first check that does not pass:
#   exit 1  the pods of statefulset/web are not all Ready
#   exit 2  the pod does not mount PVC data-<pod>, or that PVC is not Bound
#   exit 3  no headless Service named after serviceName, or <pod>.<serviceName>
#           does not resolve from pod client to the current IP of the pod
#   exit 4  boot.txt on the pod's volume holds the line of one start only: the
#           pod has not been re-created yet, or its data did not survive
set -uo pipefail
usage="usage: check.sh <web-N> [namespace]"
pod=${1:?$usage}
[[ "$pod" =~ ^web-[0-9]+$ ]] || { echo "$usage" >&2; exit 9; }
ns=(); [[ -n "${2:-}" ]] && ns=(-n "$2")
k() { kubectl "${ns[@]}" "$@"; }

want=$(k get statefulset web -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ -z "$want" ]]; then
    echo "NOT YET  no statefulset/web in this namespace"
    echo "hint     kubectl apply -f manifests/web.yaml -f manifests/client.yaml"
    exit 1
fi

# A pod counts when it is Ready and not being deleted, on 3 polls in a row:
# right after a delete the old pod lingers and the new one needs a few seconds.
rows='{range .items[*]}{.metadata.name}/{.metadata.deletionTimestamp}/'
rows+='{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}'
ready=0; streak=0
for _ in $(seq 40); do
    ready=$(k get pods -l app=web -o jsonpath="$rows" 2>/dev/null \
            | awk -F/ '$2 == "" && $3 == "True"' | grep -c .)
    if [[ "$ready" == "$want" ]]; then
        (( ++streak >= 3 )) && break
    else
        streak=0
    fi
    sleep 2
done
if (( streak < 3 )); then
    echo "NOT YET  $ready of $want pods of statefulset/web are Ready"
    echo "hint     kubectl get pods -l app=web, wait for READY 1/1, then run this check again"
    exit 1
fi
echo "OK       $want of $want pods of statefulset/web are Ready"

claim=$(k get pod "$pod" -o jsonpath=\
'{.spec.volumes[?(@.name=="data")].persistentVolumeClaim.claimName}' 2>/dev/null)
if [[ "$claim" != "data-$pod" ]]; then
    echo "NOT YET  pod $pod mounts '${claim:-<no PVC>}' as volume data, expected PVC data-$pod"
    echo "hint     volume data must come from volumeClaimTemplates (manifests/web.yaml)"
    exit 2
fi
phase=$(k get pvc "data-$pod" -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$phase" != "Bound" ]]; then
    echo "NOT YET  PVC data-$pod is ${phase:-missing}, expected Bound"
    echo "hint     kubectl describe pvc data-$pod, section Events"
    exit 2
fi
echo "OK       pod $pod mounts PVC data-$pod, Bound"

svc=$(k get statefulset web -o jsonpath='{.spec.serviceName}')
if ! cip=$(k get service "$svc" -o jsonpath='{.spec.clusterIP}' 2>/dev/null); then
    echo "NOT YET  statefulset/web sets serviceName: $svc, but there is no Service $svc"
    echo "hint     StatefulSet does not create that Service: create a headless one"
    echo "hint     (clusterIP: None) named $svc, e.g. kubectl apply -f manifests/web-svc.yaml"
    exit 3
fi
if [[ "$cip" != "None" ]]; then
    echo "NOT YET  Service $svc has clusterIP $cip, expected None (headless)"
    echo "hint     clusterIP cannot be changed in place: delete Service $svc and"
    echo "hint     create it again with clusterIP: None"
    exit 3
fi
if ! k get pod client >/dev/null 2>&1; then
    echo "NOT YET  no pod client to resolve $pod.$svc from"
    echo "hint     kubectl apply -f manifests/client.yaml"
    exit 3
fi
# CoreDNS may cache a negative answer for up to 30 seconds: retry for about 60.
ip=""; dns=""
for _ in $(seq 25); do
    ip=$(k get pod "$pod" -o jsonpath='{.status.podIP}' 2>/dev/null)
    dns=$(k exec client -- getent ahostsv4 "$pod.$svc" 2>/dev/null | awk 'NR==1 {print $1}')
    [[ -n "$ip" && "$dns" == "$ip" ]] && break
    sleep 2
done
if [[ -z "$ip" || "$dns" != "$ip" ]]; then
    echo "NOT YET  $pod.$svc resolves to '${dns:-nothing}', the IP of pod $pod is '${ip:-none}'"
    echo "hint     kubectl get endpointslices -l kubernetes.io/service-name=$svc"
    exit 3
fi
echo "OK       Service $svc is headless and $pod.$svc resolves to $ip, the IP of pod $pod"

boot=$(k exec client -- curl -sS -m 5 "http://$pod.$svc/boot.txt" 2>/dev/null)
lines=$(grep -c . <<<"$boot")
others=$(grep . <<<"$boot" | grep -vc "pod $pod$")
if (( lines == 0 )); then
    echo "NOT YET  cannot read http://$pod.$svc/boot.txt from pod client"
    echo "hint     kubectl exec client -- curl -sS http://$pod.$svc/boot.txt"
    exit 4
fi
if (( others > 0 )); then
    echo "NOT YET  boot.txt of $pod has $others line(s) written by another pod"
    echo "hint     kubectl exec client -- curl -sS http://$pod.$svc/boot.txt"
    exit 4
fi
if (( lines < 2 )); then
    echo "NOT YET  boot.txt of $pod has 1 line: its volume has seen only one start"
    echo "hint     kubectl delete pod $pod, then run this check again: the new $pod"
    echo "hint     should find the line the old one wrote"
    exit 4
fi
echo "OK       boot.txt of $pod has $lines lines, all from pod $pod: earlier starts are kept"
exit 0
