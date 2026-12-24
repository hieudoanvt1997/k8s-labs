# Đổi selector của Service sang green: vì sao kết nối cũ vẫn tới blue?

Bài viết của lab này: [Đổi selector của Service sang green: vì sao kết nối cũ vẫn tới blue?](https://heyhieudvt.com/blog/doi-selector-cua-service-sang-green-vi-sao-ket-noi-cu-van-toi-blue)

Bản ngắn cùng chủ đề: [Đổi selector Service: conntrack giữ kết nối TCP cũ ở lại pod blue](https://heyhieudvt.com/blog/doi-selector-service-conntrack-giu-ket-noi-tcp-cu-o-lai-pod-blue)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-blue-green
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Hai bản chạy song song, Service chọn blue

```bash
kubectl apply -f manifests/web.yaml -f manifests/client.yaml
kubectl rollout status deployment/web-blue --timeout=120s
kubectl rollout status deployment/web-green --timeout=120s
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl apply -f manifests/service.yaml
for i in $(seq 30); do [ "$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' | grep -c true)" = 2 ] && exit 0; sleep 1; done; exit 1
kubectl get service web -o jsonpath='selector: {.spec.selector}{"\n"}'; kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*]}{.metadata.name}{"  generation="}{.metadata.generation}{"\n"}{range .endpoints[*]}{"  "}{.targetRef.name}{"  ready="}{.conditions.ready}{"\n"}{end}{end}'
kubectl get pods -l app=web -L version -o wide
kubectl get endpointslices -l kubernetes.io/service-name=web
bash validation/check.sh blue
```

### 2. Đổi selector, cùng EndpointSlice, endpoint mới

```bash
kubectl exec client -- bash -c \
  'setsid bash /opt/keepalive-client/keepalive-client.sh > /tmp/conn.log 2>&1 < /dev/null &'

kubectl exec client -- sh -c 'for i in $(seq 20); do [ -e /tmp/done-1 ] && exit 0; sleep 0.5; done; exit 1'
kubectl exec client -- cat /tmp/conn.log
kubectl get endpointslices -l kubernetes.io/service-name=web \
  --watch-only --output-watch-events > /tmp/slice-watch.txt &
sleep 2; kubectl patch service web -p '{"spec":{"selector":{"version":"green"}}}'
sleep 5; kill $!; cat /tmp/slice-watch.txt

for i in $(seq 30); do s=$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}'); [ "$(echo "$s" | grep -c .)" = 2 ] && [ "$(echo "$s" | grep -c '^web-green-.* true$')" = 2 ] && exit 0; sleep 1; done; exit 1
kubectl get service web -o jsonpath='selector: {.spec.selector}{"\n"}'; kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*]}{.metadata.name}{"  generation="}{.metadata.generation}{"\n"}{range .endpoints[*]}{"  "}{.targetRef.name}{"  ready="}{.conditions.ready}{"\n"}{end}{end}'
kubectl get endpointslices -l kubernetes.io/service-name=web
bash validation/check.sh green
```

### 3. Kết nối mới tới green

```bash
kubectl exec client -- sh -c 'for i in $(seq 30); do n=0; for j in 1 2 3 4 5 6; do curl -s -m 2 http://web | grep -q version=green && n=$((n+1)); done; [ $n = 6 ] && exit 0; sleep 1; done; exit 1'
kubectl exec client -- sh -c 'for i in 1 2 3 4 5 6; do curl -s http://web; done'
```

### 4. Kết nối mở từ trước vẫn tới blue

```bash
kubectl exec client -- touch /tmp/send-2
kubectl exec client -- sh -c 'for i in $(seq 20); do [ -e /tmp/done-2 ] && exit 0; sleep 0.5; done; exit 1'
kubectl exec client -- cat /tmp/conn.log
```

### 5. Luật trên node chỉ còn green

```bash
kubectl rollout status -n kube-system ds/kube-proxy --timeout=120s
kubectl get pods -l app=web \
  -o custom-columns=POD:.metadata.name,VERSION:.metadata.labels.version,IP:.status.podIP
kubectl exec -n kube-system ds/kube-proxy -- iptables-save \
  | grep -E -- '^-A KUBE-SEP-.*/web.* -j DNAT' \
  | sed -E 's/.*--to-destination /DNAT to /'

```

### 6. Quay về blue rồi chuyển lại sang green

```bash
kubectl patch service web -p '{"spec":{"selector":{"version":"blue"}}}'
for i in $(seq 30); do s=$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}'); [ "$(echo "$s" | grep -c .)" = 2 ] && [ "$(echo "$s" | grep -c '^web-blue-.* true$')" = 2 ] && exit 0; sleep 1; done; exit 1
bash validation/check.sh blue
kubectl patch service web -p '{"spec":{"selector":{"version":"green"}}}'
for i in $(seq 30); do s=$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}'); [ "$(echo "$s" | grep -c .)" = 2 ] && [ "$(echo "$s" | grep -c '^web-green-.* true$')" = 2 ] && exit 0; sleep 1; done; exit 1
bash validation/check.sh green
```

### 7. Xoá blue đóng kết nối cũ

```bash
kubectl delete deployment web-blue
for i in $(seq 90); do [ -z "$(kubectl get pods -l version=blue -o name)" ] && exit 0; sleep 1; done; exit 1
kubectl exec client -- touch /tmp/send-3
kubectl exec client -- sh -c 'for i in $(seq 40); do [ -e /tmp/done-3 ] && exit 0; sleep 0.5; done; exit 1'
kubectl exec client -- cat /tmp/conn.log
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/blue-green.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
