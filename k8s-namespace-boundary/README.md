# Namespace là phạm vi tên, không phải ranh giới mạng

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml
cd k8s-namespace-boundary
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Namespace là một đoạn của tên

```bash
kubectl create namespace team-b
kubectl apply -n team-b -f manifests/api.yaml
kubectl apply -f manifests/api.yaml
kubectl wait -n team-b --for=condition=Available deploy/api --timeout=120s && kubectl wait --for=condition=Available deploy/api --timeout=120s
kubectl wait -n kube-system --for=condition=Ready pod/etcd-lab-control-plane --timeout=120s
kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt --key=/etc/kubernetes/pki/etcd/healthcheck-client.key get /registry/services/specs/ --prefix --keys-only | grep registry
```

### 2. Tên ngắn được phân giải theo namespace của pod gọi

```bash
kubectl apply -f manifests/client.yaml
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl exec client -- curl -sS http://api
```

### 3. Dòng search do kubelet ghi

```bash
kubectl exec client -- cat /etc/resolv.conf
```

### 4. Mạng không có ranh giới namespace

```bash
kubectl exec client -- curl -sS http://api.team-b
```

### 5. Thứ thật sự chặn mạng là NetworkPolicy

```bash
kubectl apply -n team-b -f manifests/chi-trong-team-b.yaml
kubectl exec client -- sh -c 'for i in $(seq 30); do curl -s -m 2 -o /dev/null http://api.team-b || exit 0; sleep 1; done; exit 1'
kubectl exec client -- curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://api.team-b
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/namespace-boundary.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
