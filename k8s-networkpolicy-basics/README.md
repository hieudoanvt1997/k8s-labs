# Kubernetes · Cấp 1 · Bài 16 · Thực hành: Giới hạn kết nối vào pod bằng NetworkPolicy

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 16 · Thực hành: Giới hạn kết nối vào pod bằng NetworkPolicy](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-16-thuc-hanh-gioi-han-ket-noi-vao-pod-bang-networ)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 16: Giới hạn kết nối vào pod bằng NetworkPolicy](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-16-gioi-han-ket-noi-vao-pod-bang-networkpolicy)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-networkpolicy-basics
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm khi chưa có NetworkPolicy

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/api.yaml
kubectl apply -f manifests/clients.yaml
kubectl rollout status deployment/api --timeout=120s
for c in frontend monitor batch; do
  kubectl wait pod/"$c" --for=condition=Ready --timeout=120s
done

cols='POD:.metadata.name,APP:.metadata.labels.app,IP:.status.podIP,NODE:.spec.nodeName'
kubectl get pods -o custom-columns="$cols"
kubectl get networkpolicy 2>&1

for path in frontend:80 frontend:8080 monitor:80 monitor:8080 batch:80; do
  c=${path%:*}; p=${path#*:}
  printf '%-14s ' "$path"
  kubectl exec "$c" -- curl -s -m 2 "http://api:$p" 2>/dev/null || echo "timed out (exit $?)"
done

bash validation/check.sh paths
```

### 2. Thêm policy cho frontend

```bash
kubectl apply -f manifests/allow-frontend.yaml
kubectl describe networkpolicy allow-frontend | sed -n '/^Spec:/,$p'

timeout 60 sh -c 'until ! kubectl exec batch -- curl -s -m 1 -o /dev/null http://api; do
  sleep 1; done'

for path in frontend:80 frontend:8080 monitor:80 monitor:8080 batch:80; do
  c=${path%:*}; p=${path#*:}
  printf '%-14s ' "$path"
  kubectl exec "$c" -- curl -s -m 2 "http://api:$p" 2>/dev/null || echo "timed out (exit $?)"
done

bash validation/check.sh paths
```

### 3. Bảng nftables của kindnetd

```bash
cols='POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName'
kubectl get pods -l app=api -o custom-columns="$cols"
for node in lab-worker lab-worker2; do
  echo "== $node"
  docker exec "$node" nft list set inet kindnet-network-policies podips-v4
done

docker exec lab-worker nft list chain inet kindnet-network-policies postrouting |
  grep -v icmpv6
kubectl get pods -l app=api

```

### 4. Mở thêm đường cho monitor

```bash
kubectl apply -f manifests/allow-monitor.yaml
kubectl get networkpolicy

timeout 60 sh -c 'until kubectl exec monitor -- curl -s -m 1 -o /dev/null http://api:8080; do
  sleep 1; done'

for path in frontend:80 frontend:8080 monitor:80 monitor:8080 batch:80; do
  c=${path%:*}; p=${path#*:}
  printf '%-14s ' "$path"
  kubectl exec "$c" -- curl -s -m 2 "http://api:$p" 2>/dev/null || echo "timed out (exit $?)"
done

bash validation/check.sh paths
```

### 5. Thêm cổng 80 cho monitor

```bash
diff manifests/allow-monitor.yaml manifests/allow-monitor-v2.yaml
kubectl apply -f manifests/allow-monitor-v2.yaml
timeout 60 sh -c 'until kubectl exec monitor -- curl -s -m 1 -o /dev/null http://api; do
  sleep 1; done'

bash validation/check.sh health
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/networkpolicy.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
