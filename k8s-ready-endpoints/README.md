# Readiness probe, EndpointSlice và kube-proxy: vì sao pod Running vẫn không nhận lưu lượng

Bài viết của lab này: [Readiness probe, EndpointSlice và kube-proxy: vì sao pod Running vẫn không nhận lưu lượng](https://heyhieudvt.com/blog/readiness-probe-endpointslice-va-kube-proxy-vi-sao-pod-running-van-kho)

Bản ngắn cùng chủ đề: [Pod Running không có nghĩa là Ready để nhận request qua Service](https://heyhieudvt.com/blog/kube-proxy-chi-gui-luu-luong-toi-endpoint-co-ready-true)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-ready-endpoints
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Running nhưng chưa Ready

```bash
kubectl apply -f manifests/web.yaml -f manifests/client.yaml
kubectl wait --for=jsonpath='{.status.phase}'=Running pod -l app=web --timeout=120s
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl get pods -l app=web -o custom-columns=\
'POD:.metadata.name,PHASE:.status.phase,'\
'READY:.status.conditions[?(@.type=="Ready")].status,'\
'REASON:.status.conditions[?(@.type=="Ready")].reason,'\
'RESTARTS:.status.containerStatuses[0].restartCount'

```

### 2. Service từ chối kết nối

```bash
kubectl exec client -- curl -s -m 3 -o /dev/null -w '%{http_code}\n' http://web
bash validation/check.sh serving
```

### 3. Luật REJECT của kube-proxy

```bash
kubectl rollout status -n kube-system ds/kube-proxy --timeout=120s
kubectl exec -n kube-system ds/kube-proxy -- iptables-save |
  grep -E -- '-A KUBE-(SERVICES|SVC-[A-Z0-9]+) .*/web'

```

### 4. Pod chưa Ready vẫn nằm trong EndpointSlice

```bash
kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.targetRef.name}{"\t"}{.addresses[0]}'\
'{"\tready="}{.conditions.ready}{"\tserving="}{.conditions.serving}'\
'{"\tterminating="}{.conditions.terminating}{"\n"}{end}'

```

### 5. Kubelet ghi lý do probe thất bại

```bash
for i in $(seq 30); do
  n=$(kubectl get events --field-selector reason=Unhealthy -o name | wc -l)
  [ "$n" -ge 3 ] && exit 0; sleep 1; done; exit 1

kubectl get events --field-selector reason=Unhealthy \
  -o custom-columns=COMPONENT:.source.component,POD:.involvedObject.name,MESSAGE:.message

```

### 6. Sửa probe, lời gọi đi qua

```bash
kubectl patch deployment web --type=json -p '[{
  "op": "replace",
  "path": "/spec/template/spec/containers/0/readinessProbe/httpGet/path",
  "value": "/"}]'

kubectl rollout status deployment/web --timeout=180s
for i in $(seq 30); do
  n=$(kubectl exec -n kube-system ds/kube-proxy -- iptables-save |
    grep -cE -- '-A KUBE-SVC-.*/web.* -j KUBE-SEP-')
  [ "$n" -ge 3 ] && exit 0; sleep 1; done; exit 1

kubectl exec client -- curl -s -m 3 -o /dev/null -w '%{http_code}\n' http://web
```

### 7. Luật DNAT thay cho luật REJECT

```bash
kubectl exec -n kube-system ds/kube-proxy -- iptables-save |
  grep -E -- '-A KUBE-(SERVICES|SVC-[A-Z0-9]+) .*/web'

bash validation/check.sh serving
```

### 8. Probe sai cổng làm rollout đứng

```bash
kubectl patch deployment web --type=json -p '[{
  "op": "replace",
  "path": "/spec/template/spec/containers/0/readinessProbe/httpGet/port",
  "value": 8080}]'

for i in $(seq 60); do
  kubectl get events --field-selector reason=Unhealthy \
    -o jsonpath='{.items[*].message}' | grep -q ':8080' && exit 0
  sleep 1; done; exit 1

bash validation/check.sh serving
pod=$(kubectl get pods -l app=web --no-headers | awk '$2 == "0/1" {print $1}')
kubectl get events --field-selector "involvedObject.name=$pod,reason=Unhealthy" \
  -o custom-columns=POD:.involvedObject.name,MESSAGE:.message

```

### 9. Đưa pod template về bản trước

```bash
kubectl rollout undo deployment/web
kubectl rollout status deployment/web --timeout=120s
bash validation/check.sh serving
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/ready-endpoints.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
