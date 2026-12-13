# ResourceQuota và LimitRange: vì sao có ResourceQuota mà thiếu LimitRange thì pod mới bị từ chối

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-resource-quota
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Trước khi có quota

```bash
kubectl apply -f manifests/web-no-resources.yaml
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,MEM-REQ:.spec.containers[0].resources.requests.memory
```

### 2. Đặt quota — và mọi deploy dừng lại

```bash
kubectl apply -f manifests/quota-only.yaml
kubectl apply -f manifests/pod-no-resources.yaml
```

### 3. Nửa còn lại

```bash
kubectl apply -f manifests/limitrange.yaml
kubectl apply -f manifests/pod-no-resources.yaml
kubectl get pods -o custom-columns=POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,CPU-LIM:.spec.containers[0].resources.limits.cpu
```

### 4. `200m` thật ra là gì

```bash
kubectl wait --for=condition=Ready pod/solo --timeout=120s
kubectl exec solo -- sh -c 'cat /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max 2>/dev/null || cat /sys/fs/cgroup/cpu/cpu.cfs_quota_us /sys/fs/cgroup/cpu/cpu.cfs_period_us /sys/fs/cgroup/memory/memory.limit_in_bytes'
```

### 5. Trần và phần đã tiêu

```bash
kubectl describe resourcequota team-quota
```

### 6. Xin quá trần

```bash
kubectl apply -f violations/greedy-pod.yaml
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
