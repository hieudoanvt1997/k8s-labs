# Kubernetes · Cấp 1 · Bài 11 · Thực hành: Đặt requests và limits mặc định cho pod bằng LimitRange

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 11 · Thực hành: Đặt requests và limits mặc định cho pod bằng LimitRange](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-11-thuc-hanh-dat-requests-va-limits-mac-dinh-cho)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 11: Đặt requests và limits mặc định cho pod bằng LimitRange](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-11-dat-requests-va-limits-mac-dinh-cho-pod-bang-l)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-limitrange
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod web trước khi có LimitRange

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=120s

kubectl get pods -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
CPU-LIM:.spec.containers[0].resources.limits.cpu,\
MEM-REQ:.spec.containers[0].resources.requests.memory,\
MEM-LIM:.spec.containers[0].resources.limits.memory

bash validation/check.sh defaults
```

### 2. Apply LimitRange

```bash
kubectl apply -f manifests/limitrange.yaml
kubectl apply -f manifests/solo.yaml
kubectl wait pod/solo --for=condition=Ready --timeout=120s

kubectl get pods -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
CPU-LIM:.spec.containers[0].resources.limits.cpu,\
MEM-REQ:.spec.containers[0].resources.requests.memory,\
MEM-LIM:.spec.containers[0].resources.limits.memory

lr='limit-ranger: {.metadata.annotations.kubernetes\.io/limit-ranger}{"\n"}'
kubectl get pod solo -o jsonpath="$lr"
tpl='template resources: {.spec.template.spec.containers[0].resources}{"\n"}'
kubectl get deployment web -o jsonpath="$tpl"

```

### 3. Pod chạy từ trước không được điền

```bash
web=$(kubectl get pods -l app=web -o name)
kubectl label "$web" reviewed=yes
kubectl get "$web" -o custom-columns=POD:.metadata.name,\
CPU-REQ:.spec.containers[0].resources.requests.cpu,REVIEWED:.metadata.labels.reviewed

bash validation/check.sh defaults
echo "== deployment web"
kubectl exec deploy/web -- grep -H . /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max
echo "== pod solo"
kubectl exec solo -- grep -H . /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max

```

### 4. Tạo lại pod web

```bash
old=$(kubectl get pods -l app=web -o name)
kubectl rollout restart deployment web
kubectl rollout status deployment web --timeout=120s
kubectl wait --for=delete "$old" --timeout=60s >/dev/null

kubectl get pods -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
CPU-LIM:.spec.containers[0].resources.limits.cpu,\
MEM-REQ:.spec.containers[0].resources.requests.memory,\
MEM-LIM:.spec.containers[0].resources.limits.memory

bash validation/check.sh defaults
```

### 5. Khai một nửa resources

```bash
kubectl apply -f manifests/capped.yaml
kubectl get pod capped -o custom-columns=\
POD:.metadata.name,CPU-REQ:.spec.containers[0].resources.requests.cpu,\
CPU-LIM:.spec.containers[0].resources.limits.cpu,\
MEM-REQ:.spec.containers[0].resources.requests.memory,\
MEM-LIM:.spec.containers[0].resources.limits.memory
lr='limit-ranger: {.metadata.annotations.kubernetes\.io/limit-ranger}{"\n"}'
kubectl get pod capped -o jsonpath="$lr"

kubectl apply -f manifests/api.yaml
kubectl describe limitrange team-defaults
```

### 6. Pod api chạy với request 300m

```bash
diff manifests/api.yaml manifests/api-fixed.yaml
kubectl apply -f manifests/api-fixed.yaml
kubectl wait pod/api --for=condition=Ready --timeout=120s
lr='limit-ranger: {.metadata.annotations.kubernetes\.io/limit-ranger}{"\n"}'
kubectl get pod api -o jsonpath="$lr"

bash validation/check.sh api
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/limitrange.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
