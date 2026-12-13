# kubectl apply trả về rồi, nhưng chưa có gì chạy

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-deployment-basics
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Lệnh trả về, việc chưa xong

```bash
kubectl apply -f manifests/nginx-deployment.yaml
kubectl rollout status deploy/nginx --timeout=120s
```

### 2. Ba pod không ai đặt tên

```bash
kubectl get pods -l app=nginx
```

### 3. Object bạn không viết ra

```bash
kubectl get rs -l app=nginx
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/deployment-3-replicas.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
