# Kubernetes · Cấp 1 · Bài 34 · Thực hành: Giới hạn quyền container bằng SecurityContext

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 34 · Thực hành: Giới hạn quyền container bằng SecurityContext](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-34-thuc-hanh-gioi-han-quyen-container-bang-securi)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 34: Giới hạn quyền container bằng SecurityContext](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-34-gioi-han-quyen-container-bang-securitycontext)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- jq.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-securitycontext
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Process của web chạy bằng ai, với quyền gì

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml -f manifests/report.yaml
kubectl rollout status deployment/web deployment/report --timeout=180s

kubectl get pods -l app=web
kubectl exec deploy/web -- sh -c \
  'id; chown 1000 /tmp/www/index.html && stat -c "owner %u  %n" /tmp/www/index.html'

bash validation/caps.sh deploy/web
bash validation/check.sh web
```

### 2. Bỏ hết capability, giữ uid 0

```bash
old=$(kubectl get pods -l app=web -o name)
kubectl apply -f manifests/web-caps.yaml
kubectl rollout status deployment/web --timeout=120s | tail -n 1
kubectl wait --for=delete $old --timeout=60s >/dev/null

kubectl exec deploy/web -- sh -c \
  'id; chown 1000 /tmp/www/index.html && stat -c "owner %u  %n" /tmp/www/index.html'

bash validation/caps.sh deploy/web
bash validation/check.sh web
```

### 3. runAsNonRoot kiểm, runAsUser đổi

```bash
kubectl apply -f manifests/web-nonroot.yaml
timeout 120 bash -c 'until kubectl get pods -l app=web | grep -q CreateContainerConfigError; do
  sleep 1; done'

kubectl get pods -l app=web
cols=SOURCE:.source.component,COUNT:.count,MESSAGE:.message
kubectl get events --field-selector reason=Failed -o custom-columns="$cols" \
  | sed -E 's/ \(pod: .*//'

bash validation/check.sh web
old=$(kubectl get pods -l app=web -o name)
kubectl apply -f manifests/web-user.yaml
kubectl rollout status deployment/web --timeout=120s | tail -n 1
kubectl wait --for=delete $old --timeout=60s >/dev/null

kubectl get pods -l app=web
kubectl exec deploy/web -- id

```

### 4. Root filesystem chỉ đọc

```bash
kubectl apply -f manifests/web-readonly.yaml
timeout 120 bash -c 'until kubectl get pods -l app=web | grep -q CrashLoopBackOff; do
  sleep 1; done'

s=.status.containerStatuses[0]
cols="NAME:.metadata.name,READY:$s.ready,RESTARTS:$s.restartCount"
kubectl get pods -l app=web -o custom-columns="$cols,EXIT:$s.lastState.terminated.exitCode"

pod=$(kubectl get pods -l app=web --sort-by=.metadata.creationTimestamp -o name | tail -n 1)
kubectl logs "$pod"

diff manifests/web-readonly.yaml manifests/web-final.yaml
old=$(kubectl get pods -l app=web -o name)
kubectl apply -f manifests/web-final.yaml
kubectl rollout status deployment/web --timeout=120s | tail -n 1
kubectl wait --for=delete $old --timeout=60s >/dev/null

kubectl exec deploy/web -- grep -E ' / | /tmp ' /proc/mounts | cut -d, -f1
bash validation/check.sh web
```

### 5. Kubelet đưa securityContext vào cấu hình container

```bash
jp='{.items[0].status.containerStatuses[0].containerID}'
cid=$(kubectl get pods -l app=web -o jsonpath="$jp")
docker exec lab-worker crictl inspect "${cid#containerd://}" \
  | jq '.info.runtimeSpec | {user: .process.user, capabilities: .process.capabilities,
        readonly: .root.readonly}'

```

### 6. Đưa report qua cả bốn chặng

```bash
bash validation/check.sh report
diff manifests/report.yaml manifests/report-v2.yaml
old=$(kubectl get pods -l app=report -o name)
kubectl apply -f manifests/report-v2.yaml
kubectl rollout status deployment/report --timeout=120s | tail -n 1
kubectl wait --for=delete $old --timeout=60s >/dev/null

bash validation/check.sh report
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/securitycontext.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
