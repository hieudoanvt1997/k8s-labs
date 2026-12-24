# ResourceQuota và LimitRange: vì sao có ResourceQuota mà thiếu LimitRange thì pod mới bị từ chối

Bài viết của lab này: [ResourceQuota và LimitRange: vì sao có ResourceQuota mà thiếu LimitRange thì pod mới bị từ chối](https://heyhieudvt.com/blog/resourcequota-va-limitrange-vi-sao-quota-thieu-limitrange-se-chan-moi-tien-trinh-deploy)

Bản ngắn cùng chủ đề: [ResourceQuota thiếu LimitRange chặn mọi pod mới không khai resources](https://heyhieudvt.com/blog/resourcequota-thieu-limitrange-chan-moi-pod-moi-khong-khai-resources)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-resource-quota
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Trước khi có quota

```bash
kubectl apply -f manifests/web-no-resources.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl get pods -l app=web -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
MEM-REQ:.spec.containers[0].resources.requests.memory

bash validation/check.sh ceiling
```

### 2. Đặt quota, pod mới bị từ chối

```bash
kubectl apply -f manifests/quota-only.yaml
kubectl apply -f manifests/pod-no-resources.yaml
kubectl get pods -l app=web
```

### 3. Thêm LimitRange

```bash
kubectl apply -f manifests/limitrange.yaml
kubectl apply -f manifests/pod-no-resources.yaml
kubectl get pods -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
CPU-LIM:.spec.containers[0].resources.limits.cpu

bash validation/check.sh ceiling
```

### 4. Xin quá trần

```bash
kubectl describe resourcequota team-quota
kubectl apply -f violations/greedy-pod.yaml
```

### 5. Tạo lại pod cũ

```bash
kubectl rollout restart deployment web
bash validation/check.sh web
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/quota.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
