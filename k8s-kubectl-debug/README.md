# Kubernetes · Cấp 1 · Bài 21 · Thực hành: Gỡ lỗi container không có shell bằng kubectl debug

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 21 · Thực hành: Gỡ lỗi container không có shell bằng kubectl debug](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-21-thuc-hanh-go-loi-container-khong-co-shell-bang)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 21: Gỡ lỗi container không có shell bằng kubectl debug](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-21-go-loi-container-khong-co-shell-bang-kubectl-d)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-kubectl-debug
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod web và một image không có shell

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml -f manifests/api.yaml
kubectl wait pod/web pod/api --for=condition=Ready --timeout=180s

kubectl get pods
cols='NAME:.metadata.name,CONTAINER:.spec.containers[*].name,NODE:.spec.nodeName'
kubectl get pods -o custom-columns="$cols"

for prog in sh ls cat; do
  kubectl exec web -- "$prog" 2>&1 | grep -o 'exec: "[a-z]*": [^:]*'
done

bash validation/check.sh web peek
```

### 2. Gắn container gỡ lỗi peek vào web

```bash
img=busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
kubectl debug web --image="$img" --container=peek -- sleep 1d
kubectl wait pod/web --timeout=120s \
  --for=jsonpath='{.status.ephemeralContainerStatuses[0].state.running.startedAt}'

kubectl get pod web
cols='REASON:.reason,FROM:.source.component,CONTAINER:.involvedObject.fieldPath'
kubectl get events --field-selector involvedObject.name=web \
  --sort-by=.metadata.creationTimestamp -o custom-columns="$cols"

kubectl exec web -c peek -- ps -o pid,user,args
kubectl exec web -c peek -- wget -qO- http://localhost:8080 | head -n 1

bash validation/check.sh web peek
```

### 3. Gắn peek2 với --target=app

```bash
img=busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
kubectl debug web --image="$img" --container=peek2 --target=app -- sleep 1d
kubectl wait pod/web --timeout=120s \
  --for=jsonpath='{.status.ephemeralContainerStatuses[?(@.name=="peek2")].state.running.startedAt}'

kubectl exec web -c peek2 -- ps -o pid,user,args
kubectl exec web -c peek2 -- ls / | xargs echo '/:'
kubectl exec web -c peek2 -- ls /proc/1/root/ | xargs echo '/proc/1/root/:'

f='{range .spec.ephemeralContainers[*]}{.name}{"  target="}{.targetContainerName}'
f="$f"'{"  add="}{.securityContext.capabilities.add}{"\n"}{end}'
kubectl get pod web -o jsonpath="$f"

bash validation/check.sh web peek2
```

### 4. Namespace của từng container trên node

```bash
for c in app peek peek2; do
  cid=$(docker exec lab-worker crictl ps -q --name "^$c\$" --label io.kubernetes.pod.name=web)
  pid=$(docker exec lab-worker crictl inspect -o go-template --template '{{.info.pid}}' "$cid")
  ns=$(docker exec lab-worker readlink /proc/"$pid"/ns/pid /proc/"$pid"/ns/net)
  echo "$c" $ns
done

```

### 5. Container gỡ lỗi ở lại trong pod

```bash
cid=$(docker exec lab-worker crictl ps -q --name '^peek$' --label io.kubernetes.pod.name=web)
pid=$(docker exec lab-worker crictl inspect -o go-template --template '{{.info.pid}}' "$cid")
docker exec lab-worker kill -9 "$pid"
kubectl wait pod/web --timeout=60s \
  --for=jsonpath='{.status.ephemeralContainerStatuses[0].state.terminated.exitCode}'=137

kubectl get pod web
f='{range .status.ephemeralContainerStatuses[*]}{.name}{"  exitCode="}'
f="$f"'{.state.terminated.exitCode}{"  restartCount="}{.restartCount}{"\n"}{end}'
kubectl get pod web -o jsonpath="$f"

kubectl patch pod web --subresource=ephemeralcontainers --type=json \
  -p '[{"op": "remove", "path": "/spec/ephemeralContainers/0"}]' 2>&1

```

### 6. Đọc file cấu hình mà api thấy

```bash
img=busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
kubectl debug api --image="$img" --container=inspect --target=server -- sleep 1d
kubectl wait pod/api --timeout=120s \
  --for=jsonpath='{.status.ephemeralContainerStatuses[0].state.running.startedAt}'

kubectl exec api -c inspect -- ps -o pid,user,args
kubectl exec api -c inspect -- cat /proc/1/root/etc/api/settings.yaml

bash validation/check.sh api inspect
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/debug.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
