# Kubernetes · Cấp 1 · Bài 5 · Thực hành: Init container và cách đọc lỗi khi pod chưa khởi động

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 5 · Thực hành: Init container và cách đọc lỗi khi pod chưa khởi động](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-5-thuc-hanh-init-container-va-cach-doc-loi-khi-po)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 5: Init container và cách đọc lỗi khi pod chưa khởi động](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-5-init-container-va-cach-doc-loi-khi-pod-chua-kho)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-init-containers
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod web đang ở đâu

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml
kubectl wait deployment/web --for=jsonpath='{.status.replicas}'=1 --timeout=60s
kubectl wait pods -l app=web --timeout=180s \
  --for=jsonpath='{.status.initContainerStatuses[0].state.waiting.reason}'=CrashLoopBackOff

kubectl get deployment web
kubectl get pods -l app=web

pod=$(kubectl get pods -l app=web -o name)
ph='phase={.status.phase}{"\n"}'
cond='{range .status.conditions[?(@.type=="Initialized")]}'
cond="$cond"'Initialized={.status} {.reason}: {.message}{"\n"}{end}'
init='{range .status.initContainerStatuses[*]}init {.name}: {.state.waiting.reason}'
init="$init"' last-exit={.lastState.terminated.exitCode} restarts={.restartCount}{"\n"}{end}'
main='{range .status.containerStatuses[*]}main {.name}: {.state.waiting.reason}{"\n"}{end}'
kubectl get "$pod" -o jsonpath="$ph$cond$init$main"

bash validation/check.sh web
```

### 2. Log nằm ở init container

```bash
pod=$(kubectl get pods -l app=web -o name)
kubectl logs "$pod"

pod=$(kubectl get pods -l app=web -o name)
kubectl logs "$pod" -c wait-db

```

### 3. Trên node chỉ có container của wait-db

```bash
pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
rc='restartCount={.status.initContainerStatuses[0].restartCount}{"\n"}'
kubectl get pod "$pod" -o jsonpath="$rc"
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.name="$pod" \
  | awk -F '  +' '{print $5, $6, $4}'

docker exec lab-worker sh -c 'cd /var/log/pods/lab_web-*/ && ls -R'
```

### 4. Tạo Service db, pod cũ chạy tiếp

```bash
kubectl get pods -l app=web --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl apply -f manifests/db.yaml
kubectl wait deployment/web --for=condition=Available --timeout=300s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

bash validation/check.sh web
pod=$(kubectl get pods -l app=web -o name)
init='{range .status.initContainerStatuses[*]}init {.name}: {.state.terminated.startedAt}'
init="$init"' -> {.state.terminated.finishedAt} restarts={.restartCount}{"\n"}{end}'
main='{range .status.containerStatuses[*]}main {.name}: {.state.running.startedAt}{"\n"}{end}'
kubectl get "$pod" -o jsonpath="$init$main"

```

### 5. api kẹt ở Init:0/1

```bash
kubectl apply -f manifests/api.yaml
kubectl wait deployment/api --for=jsonpath='{.status.replicas}'=1 --timeout=60s
timeout 60 sh -c 'until kubectl logs deployment/api -c wait-db 2>/dev/null \
  | grep -q retrying; do sleep 1; done'
kubectl get pods -l app=api

kubectl logs deployment/api -c wait-db --tail=2
diff manifests/api.yaml manifests/api-fixed.yaml
kubectl apply -f manifests/api-fixed.yaml
kubectl rollout status deployment/api --timeout=120s

bash validation/check.sh api
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/init.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
