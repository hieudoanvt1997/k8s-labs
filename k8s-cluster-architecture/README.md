# Kubernetes · Cấp 0 · Bài 2 · Thực hành: Các thành phần của một cụm Kubernetes

Bài viết của lab này: [Kubernetes · Cấp 0 · Bài 2 · Thực hành: Các thành phần của một cụm Kubernetes](https://heyhieudvt.com/blog/control-plane-la-static-pod-con-kubelet-la-dich-vu-tren-node)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 0 · Bài 2: Các thành phần của một cụm Kubernetes](https://heyhieudvt.com/blog/control-plane-la-pod-trong-kube-system-kubelet-la-dich-vu-tren-node)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-cluster-architecture
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Control plane là bốn pod trên lab-control-plane

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl get nodes
kubectl get pods -n kube-system -o wide --sort-by=.spec.nodeName
bash validation/check.sh components
```

### 2. Kubelet là dịch vụ trên node và chạy static pod

```bash
kubectl get pods -A | grep -c kubelet
docker exec lab-worker systemctl is-active kubelet

docker exec lab-worker crictl ps
docker exec lab-control-plane ls /etc/kubernetes/manifests
cols=NAME:.metadata.name,OWNER:.metadata.ownerReferences[0].kind
src='SOURCE:.metadata.annotations.kubernetes\.io/config\.source'
kubectl get pods -n kube-system -o custom-columns="$cols,$src"

kubectl delete pod -n kube-system kube-scheduler-lab-control-plane
kubectl wait --for=create -n kube-system pod/kube-scheduler-lab-control-plane --timeout=60s
docker exec lab-control-plane crictl ps --name kube-scheduler

```

### 3. Không có scheduler, pod được tạo nhưng không có node

```bash
docker exec lab-control-plane mv /etc/kubernetes/manifests/kube-scheduler.yaml /root/
kubectl wait --for=delete -n kube-system pod/kube-scheduler-lab-control-plane --timeout=120s

kubectl apply -f manifests/web.yaml
kubectl wait deployment/web --for=jsonpath='{.status.replicas}'=2 --timeout=60s
sleep 10
kubectl get pods -o wide

cols=REASON:.reason,COMPONENT:.reportingComponent,OBJECT:.involvedObject.name
kubectl get events --sort-by=.metadata.creationTimestamp -o custom-columns="$cols"

bash validation/check.sh scheduled
```

### 4. Trả scheduler về, pod có node và chạy

```bash
kubectl get pods -n kube-system -l tier=control-plane
docker exec lab-control-plane ls /etc/kubernetes/manifests

kubectl get pods -l app=web --watch-only --output-watch-events > /tmp/web.txt &
sleep 2
docker exec lab-control-plane mv /root/kube-scheduler.yaml /etc/kubernetes/manifests/
kubectl rollout status deployment/web --timeout=180s > /dev/null
sleep 1; kill $!; cat /tmp/web.txt

kubectl get pods -o wide
bash validation/check.sh scheduled
```

### 5. Mọi object là key trong etcd

```bash
cols=REASON:.reason,COMPONENT:.reportingComponent,OBJECT:.involvedObject.name
kubectl get events --sort-by=.metadata.creationTimestamp -o custom-columns="$cols"

kubectl wait -n kube-system --for=condition=Ready pod/etcd-lab-control-plane --timeout=60s
pki=/etc/kubernetes/pki/etcd
kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 --cacert=$pki/ca.crt \
  --cert=$pki/healthcheck-client.crt --key=$pki/healthcheck-client.key \
  get /registry/ --prefix --keys-only \
  | grep -E '^/registry/(deployments|replicasets|pods)/lab/'

```

### 6. Tắt kube-controller-manager

```bash
docker exec lab-control-plane mv /etc/kubernetes/manifests/kube-controller-manager.yaml /root/
kubectl wait --for=delete -n kube-system \
  pod/kube-controller-manager-lab-control-plane --timeout=120s

kubectl scale deployment web --replicas=3
sleep 10
kubectl get deployment web
kubectl get replicaset

docker exec lab-control-plane mv /root/kube-controller-manager.yaml /etc/kubernetes/manifests/
kubectl rollout status deployment/web --timeout=180s

kubectl get pods -o wide
bash validation/check.sh scaled
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/cluster-architecture.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
