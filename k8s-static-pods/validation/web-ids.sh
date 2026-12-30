#!/usr/bin/env bash
# Print the identity of static pod web on both sides:
#   api   what the API server stores for mirror pod web-lab-worker: its UID,
#         the annotations the kubelet wrote on it, and its owner
#   node  the container that the kubelet on lab-worker runs for the pod:
#         container ID (13 characters, like crictl), attempt, and the pod UID
#         the kubelet labelled it with
#
#   bash validation/web-ids.sh
set -euo pipefail

node=lab-worker
pod=web-$node

t='api   uid={{.metadata.uid}}{{"\n"}}'
t+='{{range $k, $v := .metadata.annotations}}api   {{$k}}={{$v}}{{"\n"}}{{end}}'
t+='{{range .metadata.ownerReferences}}api   owner={{.kind}}/{{.name}}{{"\n"}}{{end}}'
kubectl get pod "$pod" -o go-template --template "$t"

c=$(docker exec "$node" crictl ps -q --name '^web$' --label io.kubernetes.pod.name="$pod")
n='node  container={{printf "%.13s" .status.id}} attempt={{.status.metadata.attempt}}'
n+=' pod-uid={{index .status.labels "io.kubernetes.pod.uid"}}'
for id in $c; do
    docker exec "$node" crictl inspect -o go-template --template "$n" "$id"
done
