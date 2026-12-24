# Liveness probe hỏng: kubelet khởi động lại container trong cùng pod

Bài viết của lab này: [Liveness probe hỏng: kubelet khởi động lại container trong cùng pod](https://heyhieudvt.com/blog/liveness-probe-hong-kubelet-khoi-dong-lai-container-trong-cung-pod)

Bản ngắn cùng chủ đề: [Liveness probe hỏng: kubelet chạy lại container trong pod cũ](https://heyhieudvt.com/blog/liveness-probe-hong-kubelet-chay-lai-container-trong-pod-cu)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-probes
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Probe đến từ kubelet trên node chạy pod

```bash
kubectl apply -f manifests/web.yaml
kubectl rollout status deploy/web --timeout=120s
timeout 60 bash -c \
  'until [ "$(kubectl logs deploy/web | grep -c kube-probe)" -ge 3 ]; do sleep 1; done'

kubectl logs deploy/web --tail=3
node=$(kubectl get pods -l app=web -o jsonpath='{.items[0].spec.nodeName}')
echo "pod web runs on $node"
for n in lab-worker lab-worker2; do
  echo "kubelet on $n:"
  kubectl get --raw "/api/v1/nodes/$n/proxy/metrics/probes" \
    | grep '^prober_probe_total.*pod="web-' \
    | sed -E 's/.*pod="([^"]+)".*probe_type="([^"]+)",result="([^"]+)"\} /  \1 \2 \3 /' \
    | grep . || echo "  no probe of pod web"
done

```

### 2. Pod trước khi probe hỏng

```bash
kubectl get pods -l app=web -o custom-columns=\
NAME:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName,\
RESTARTS:.status.containerStatuses[0].restartCount

bash validation/check.sh 0
```

### 3. Cùng pod, RESTARTS lên 1

```bash
kubectl get pods -l app=web --watch-only --output-watch-events > /tmp/w.txt &
sleep 2; kubectl exec deploy/web -- touch /tmp/unhealthy
kubectl wait pod -l app=web --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1 >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

kubectl get pods -l app=web -o custom-columns=\
NAME:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName,\
RESTARTS:.status.containerStatuses[0].restartCount

bash validation/check.sh 1
```

### 4. Event cho biết ai làm gì

```bash
sel=reason!=Pulling,reason!=Pulled,reason!=Created
kubectl get events --field-selector "$sel" --sort-by=.lastTimestamp -o custom-columns=\
FROM:.reportingComponent,HOST:.source.host,REASON:.reason,COUNT:.count,MESSAGE:.message

```

### 5. Container mới không mang file của container cũ

```bash
kubectl rollout status deploy/web --timeout=60s
kubectl exec deploy/web -- ls /tmp/unhealthy
```

### 6. Trạng thái container không ghi lý do

```bash
kubectl get pods -l app=web -o custom-columns=\
NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount,\
LAST_REASON:.status.containerStatuses[0].lastState.terminated.reason,\
LAST_EXIT:.status.containerStatuses[0].lastState.terminated.exitCode
kubectl logs deploy/web --previous | grep -E 'kube-probe|SIGQUIT' | tail -n 4

```

### 7. kubelet đếm probe hỏng

```bash
node=$(kubectl get pods -l app=web -o jsonpath='{.items[0].spec.nodeName}')
kubectl get --raw "/api/v1/nodes/$node/proxy/metrics/probes" \
  | grep '^prober_probe_total.*pod="web-' \
  | sed -E 's/.*pod="([^"]+)".*probe_type="([^"]+)",result="([^"]+)"\} /\1 \2 \3 /'

```

### 8. Tự làm: probe gọi sai đường dẫn

```bash
kubectl apply -f manifests/web-bad-path.yaml
kubectl rollout status deploy/web --timeout=120s
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 1 ]; do sleep 1; done'

kubectl wait pod -l app=web --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1

bash validation/check.sh 0
pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl get events --field-selector involvedObject.name=$pod,reason=Unhealthy \
  -o custom-columns=FROM:.reportingComponent,COUNT:.count,MESSAGE:.message

kubectl apply -f manifests/web.yaml
kubectl rollout status deploy/web --timeout=120s
bash validation/check.sh 0
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/probes.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
