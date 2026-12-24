# Pod Security Admission: cưỡng chế bốn thiết lập bảo mật tại tầng API server

Bài viết của lab này: [Pod Security Admission: cưỡng chế bốn thiết lập bảo mật tại tầng API server](https://heyhieudvt.com/blog/pod-security-admission-cuong-che-bon-thiet-lap-bao-mat-tai-tang-api-server)

Bản ngắn cùng chủ đề: [securityContext chỉ là đề nghị: nhãn enforce mới khiến API server chặn pod](https://heyhieudvt.com/blog/securitycontext-chi-la-de-nghi-nhan-enforce-moi-khien-api-server-chan)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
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
bash validation/check.sh hardened
```

### 3. Ai cưỡng chế

```bash
kubectl get namespace lab -o yaml | grep pod-security
kubectl apply -f violations/privileged-pod.yaml
kubectl get pods
bash validation/check.sh enforced
```

### 4. Chỉ còn warn thì pod vẫn được tạo

```bash
kubectl label namespace lab pod-security.kubernetes.io/enforce-
kubectl apply -f violations/privileged-pod.yaml
kubectl wait --for=condition=Ready pod/danger --timeout=60s
```

### 5. Đặt lại nhãn, pod đang chạy vẫn ở đó

```bash
kubectl label namespace lab pod-security.kubernetes.io/enforce=baseline
kubectl get pod danger
bash validation/check.sh enforced
```

### 6. Dọn pod vi phạm còn sót

```bash
kubectl delete pod danger
bash validation/check.sh enforced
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
