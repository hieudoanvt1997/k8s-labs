# Sửa ConfigMap không làm Deployment rollout, kubelet chỉ thay file

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml
cd k8s-configmap-reload
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. nginx đọc cấu hình từ ConfigMap

```bash
kubectl apply -f manifests/web-config-v1.yaml
kubectl apply -f manifests/web.yaml
kubectl wait --for=condition=Available deploy/web --timeout=120s
kubectl apply -f manifests/client.yaml
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl exec client -- curl -sS http://web
```

### 2. Sửa ConfigMap không làm Deployment rollout

```bash
kubectl apply -f manifests/web-config-v2.yaml
kubectl get rs -l app=web
```

### 3. kubelet thay file bằng cách đổi symlink ..data

```bash
kubectl exec deploy/web -- sh -c 'for i in $(seq 180); do grep -q config=v2 /etc/nginx/conf.d/default.conf && exit 0; sleep 1; done; exit 1'
kubectl exec deploy/web -- cat /etc/nginx/conf.d/default.conf
kubectl exec deploy/web -- find /etc/nginx/conf.d -mindepth 1 -maxdepth 1 -printf '%y %f %l\n' | sort
```

### 4. Độ trễ do chu kỳ đồng bộ của kubelet

```bash
kubectl get --raw "/api/v1/nodes/$(kubectl get pod -l app=web -o jsonpath='{.items[0].spec.nodeName}')/proxy/configz" | grep -o '"syncFrequency":"[^"]*"\|"configMapAndSecretChangeDetectionStrategy":"[^"]*"'
```

### 5. File đã đổi, process vẫn chạy bản cũ

```bash
kubectl exec client -- curl -sS http://web
```

### 6. Process đọc lại file thì cấu hình mới có tác dụng

```bash
kubectl exec deploy/web -- nginx -s reload
kubectl exec client -- sh -c 'for i in $(seq 30); do curl -s http://web | grep -q config=v2 && exit 0; sleep 1; done; exit 1'
kubectl exec client -- curl -sS http://web
```

### 7. Pod mới đọc bản ConfigMap đang có

```bash
kubectl apply -f manifests/web-config-v3.yaml
kubectl rollout restart deploy/web
kubectl rollout status deploy/web --timeout=120s
kubectl exec client -- sh -c 'for i in $(seq 30); do curl -s http://web | grep -q config=v3 && exit 0; sleep 1; done; exit 1'
kubectl exec client -- curl -sS http://web
```

### 8. Restart là một lần sửa pod template

```bash
kubectl get rs -l app=web --sort-by=.metadata.creationTimestamp
kubectl get deploy web -o jsonpath='{.spec.template.metadata.annotations}'
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/configmap-reload.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
