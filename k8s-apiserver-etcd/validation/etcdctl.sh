#!/usr/bin/env bash
# Runs etcdctl inside the etcd pod of the kind cluster. Arguments go to etcdctl:
#
#   bash validation/etcdctl.sh get /registry/configmaps/lab/app --keys-only
#
# etcd only accepts clients with a certificate signed by its own CA. kubeadm,
# which kind uses to build the control plane, leaves one such client
# certificate on the node for health checks; this script borrows it.
set -euo pipefail
pki=/etc/kubernetes/pki/etcd
exec kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 --cacert="$pki/ca.crt" \
  --cert="$pki/healthcheck-client.crt" --key="$pki/healthcheck-client.key" "$@"
