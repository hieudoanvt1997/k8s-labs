# Rollout rơi request vì tín hiệu dừng không chờ kube-proxy gỡ luật

Bài viết của lab này: [Rollout rơi request vì tín hiệu dừng không chờ kube-proxy gỡ luật](https://heyhieudvt.com/blog/rollout-roi-request-vi-tin-hieu-dung-khong-cho-kube-proxy-go-luat)

Bản ngắn cùng chủ đề: [Khi xoá pod, kubelet dừng app trước hay kube-proxy gỡ luật trước?](https://heyhieudvt.com/blog/khi-xoa-pod-kubelet-dung-app-truoc-hay-kube-proxy-go-luat-truoc)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-graceful-shutdown
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm và EndpointSlice trước khi đổi gì

```bash
kubectl apply -f manifests/web.yaml -f manifests/client.yaml
kubectl rollout status deploy/web --timeout=120s
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl get pods -o custom-columns=NAME:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName
fmt='{range .items[*].endpoints[*]}{.targetRef.name} {.addresses[0]} {.conditions}{"\n"}{end}'
kubectl get endpointslice -l kubernetes.io/service-name=web -o jsonpath="$fmt"

bash validation/check.sh
```

### 2. Rollout dưới tải, chưa có preStop

```bash
kubectl exec client -- curl -s -m 2 -H 'Connection: close' --rate 150/s \
  -w '%{http_code} %{exitcode}\n' 'http://web/[1-6000]' > /tmp/load.txt &
load=$!; sleep 2; kubectl rollout restart deploy/web
kubectl rollout status deploy/web --timeout=120s > /dev/null
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 2 ]; do sleep 1; done'
kill -0 $load 2> /dev/null || echo "load ended before the old pods were gone: send more requests"
wait $load
awk '$2 == 200 {print "200 from", $1; next} {print "failed, curl exit", $NF}' /tmp/load.txt \
  | sort | uniq -c

```

### 3. Luật của Service trên node của client

```bash
docker exec lab-worker iptables-save -t nat | grep -o '"lab/web -> [0-9.:]*"'
```

### 4. Tín hiệu dừng đến trước khi luật được gỡ

```bash
pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
ip=$(kubectl get pod "$pod" -o jsonpath='{.status.podIP}')
kubectl logs --follow "$pod" > /tmp/stop.log 2>&1 &
sleep 1; date -u +"%T.%3N delete pod $pod ($ip)"
kubectl delete pod "$pod" --wait=false > /dev/null
timeout 30 bash -c \
  "while docker exec lab-worker iptables-save -t nat | grep -q '$ip:80'; do :; done"
date -u +"%T.%3N lab-worker: no rule sends traffic to $ip:80"
answer=$(kubectl exec client -- curl -s -m 1 "http://$ip/" || echo "nothing")
date -u +"%T.%3N $pod answers: $answer"
fmt='{range .items[*].endpoints[*]}{.targetRef.name} {.conditions}{"\n"}{end}'
kubectl get endpointslice -l kubernetes.io/service-name=web -o jsonpath="$fmt" \
  | grep "^$pod " || echo "$pod is no longer in the EndpointSlice"
kubectl wait --for=delete pod/"$pod" --timeout=60s > /dev/null; wait
date -u +"%T.%3N pod $pod is gone"; grep -m1 signal /tmp/stop.log

```

### 5. preStop giữ pod trả lời trong lúc luật được gỡ

```bash
kubectl apply -f manifests/web-prestop.yaml
kubectl rollout status deploy/web --timeout=120s
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 2 ]; do sleep 1; done'

pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
ip=$(kubectl get pod "$pod" -o jsonpath='{.status.podIP}')
kubectl logs --follow "$pod" > /tmp/stop.log 2>&1 &
sleep 1; date -u +"%T.%3N delete pod $pod ($ip)"
kubectl delete pod "$pod" --wait=false > /dev/null
timeout 30 bash -c \
  "while docker exec lab-worker iptables-save -t nat | grep -q '$ip:80'; do :; done"
date -u +"%T.%3N lab-worker: no rule sends traffic to $ip:80"
answer=$(kubectl exec client -- curl -s -m 1 "http://$ip/" || echo "nothing")
date -u +"%T.%3N $pod answers: $answer"
fmt='{range .items[*].endpoints[*]}{.targetRef.name} {.conditions}{"\n"}{end}'
kubectl get endpointslice -l kubernetes.io/service-name=web -o jsonpath="$fmt" \
  | grep "^$pod " || echo "$pod is no longer in the EndpointSlice"
kubectl wait --for=delete pod/"$pod" --timeout=60s > /dev/null; wait
date -u +"%T.%3N pod $pod is gone"; grep -m1 signal /tmp/stop.log

```

### 6. Rollout dưới tải, có preStop

```bash
kubectl rollout status deploy/web --timeout=120s
kubectl exec client -- curl -s -m 2 -H 'Connection: close' --rate 150/s \
  -w '%{http_code} %{exitcode}\n' 'http://web/[1-6000]' > /tmp/load.txt &
load=$!; sleep 2; kubectl rollout restart deploy/web
kubectl rollout status deploy/web --timeout=120s > /dev/null
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 2 ]; do sleep 1; done'
kill -0 $load 2> /dev/null || echo "load ended before the old pods were gone: send more requests"
wait $load
awk '$2 == 200 {print "200 from", $1; next} {print "failed, curl exit", $NF}' /tmp/load.txt \
  | sort | uniq -c

bash validation/check.sh
```

### 7. Tự làm: grace period quá ngắn cắt request dài

```bash
kubectl apply -f manifests/web-short-grace.yaml
kubectl rollout status deploy/web --timeout=120s
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 2 ]; do sleep 1; done'

pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
ip=$(kubectl get pod "$pod" -o jsonpath='{.status.podIP}')
kubectl exec client -- curl -s -m 60 -o /dev/null \
  -w '%{size_download} bytes, curl exit %{exitcode}\n' "http://$ip/slow" > /tmp/slow.txt &
dl=$!; sleep 1; date -u +"%T delete pod $pod"
kubectl delete pod "$pod" --wait=false > /dev/null
wait $dl; date -u +"%T download ended"; cat /tmp/slow.txt

bash validation/check.sh
kubectl apply -f manifests/web-prestop.yaml
kubectl rollout status deploy/web --timeout=120s
timeout 60 bash -c \
  'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 2 ]; do sleep 1; done'

pod=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
ip=$(kubectl get pod "$pod" -o jsonpath='{.status.podIP}')
kubectl exec client -- curl -s -m 60 -o /dev/null \
  -w '%{size_download} bytes, curl exit %{exitcode}\n' "http://$ip/slow" > /tmp/slow.txt &
dl=$!; sleep 1; date -u +"%T delete pod $pod"
kubectl delete pod "$pod" --wait=false > /dev/null
wait $dl; date -u +"%T download ended"; cat /tmp/slow.txt

bash validation/check.sh
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/shutdown.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
