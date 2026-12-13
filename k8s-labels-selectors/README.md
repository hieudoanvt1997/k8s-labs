# Đổi một nhãn và pod rời khỏi controller đang quản nó

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-labels-selectors
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Năm pod, hai chủ

```bash
kubectl apply -f manifests/hai-deployment.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=2 deploy/web-a --timeout=120s && kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web-b --timeout=120s
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,APP:.metadata.labels.app,OWNER:.metadata.ownerReferences[0].name
```

### 2. Selector bạn không viết ra

```bash
kubectl get deploy,rs -l app=web -o custom-columns=KIND:.kind,NAME:.metadata.name,SELECTOR:.spec.selector.matchLabels
```

### 3. Pod mồ côi không bị nhận nuôi

```bash
kubectl apply -f manifests/pod-le-loi.yaml
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,OWNER:.metadata.ownerReferences[0].name
```

### 4. Đổi một nhãn, hai chuyện xảy ra

```bash
kubectl label $(kubectl get pods -l app=web -o name | grep web-a | head -1) app=da-doi --overwrite
kubectl wait --for=jsonpath='{.status.readyReplicas}'=2 deploy/web-a --timeout=120s
kubectl get pods -o custom-columns=POD:.metadata.name,APP:.metadata.labels.app,OWNER:.metadata.ownerReferences[0].name
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/labels-selectors.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
