# Pod Security Admission: cưỡng chế bốn thiết lập bảo mật tại tầng API server

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-pod-security-baseline
kubectl create namespace lab
kubectl label namespace lab pod-security.kubernetes.io/enforce=baseline
kubectl label namespace lab pod-security.kubernetes.io/enforce-version=v1.29
kubectl label namespace lab pod-security.kubernetes.io/audit=baseline
kubectl label namespace lab pod-security.kubernetes.io/audit-version=v1.29
kubectl label namespace lab pod-security.kubernetes.io/warn=baseline
kubectl label namespace lab pod-security.kubernetes.io/warn-version=v1.29
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Không ai bắt buộc gì cả

```bash
kubectl apply -f manifests/
kubectl wait --for=condition=available deploy/web deploy/web-default --timeout=120s
kubectl exec deploy/web-default -- grep -E '^Cap(Prm|Eff|Bnd)' /proc/1/status
```

### 2. Bỏ hết rồi thêm lại

```bash
kubectl exec deploy/web -- grep -E '^Cap(Prm|Eff|Bnd)' /proc/1/status
```

### 3. Thứ bạn không xin vẫn được đưa

```bash
kubectl exec deploy/web-default -- ls /var/run/secrets/kubernetes.io
kubectl exec deploy/web -- ls /var/run/secrets/kubernetes.io
```

### 4. Ai cưỡng chế

```bash
kubectl apply -f violations/privileged-pod.yaml
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/pod-security.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
