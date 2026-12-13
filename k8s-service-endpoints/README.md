# Pod đổi IP liên tục: vì sao Service vẫn trỏ đúng

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-service-endpoints
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Hai loại địa chỉ

```bash
kubectl apply -f manifests/web.yaml -f manifests/web-service.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName
kubectl get svc web -o wide
```

### 2. Object ở giữa

```bash
kubectl get endpointslices -l kubernetes.io/service-name=web -o custom-columns=SLICE:.metadata.name,ENDPOINTS:.endpoints[*].addresses,READY:.endpoints[*].conditions.ready
```

### 3. Pod đổi, danh sách theo kịp

```bash
kubectl delete pod -l app=web
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName
kubectl get endpointslices -l kubernetes.io/service-name=web -o custom-columns=SLICE:.metadata.name,ENDPOINTS:.endpoints[*].addresses,READY:.endpoints[*].conditions.ready
```

### 4. Có địa chỉ, không có đích

```bash
kubectl apply -f manifests/service-sai-nhan.yaml
kubectl get endpointslices -o 'custom-columns=SLICE:.metadata.name,SERVICE:.metadata.labels.kubernetes\.io/service-name,ENDPOINTS:.endpoints[*].addresses'
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/service-endpoints.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
