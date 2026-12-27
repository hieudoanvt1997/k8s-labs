# Kubernetes · Cấp 1 · Bài 20 · Thực hành: Chẩn đoán pod không chạy qua event và trạng thái

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 20 · Thực hành: Chẩn đoán pod không chạy qua event và trạng thái](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-20-thuc-hanh-chan-doan-pod-khong-chay-qua-event-v)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 20: Chẩn đoán pod không chạy qua event và trạng thái](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-20-chan-doan-pod-khong-chay-qua-event-va-trang-th)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-pod-troubleshooting
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Bốn pod hỏng nhìn từ kubectl get pods

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/wrong-node.yaml -f manifests/wrong-image.yaml \
  -f manifests/bad-config.yaml -f manifests/memory-hog.yaml
timeout 180 sh -c 'until kubectl get events -o name \
  --field-selector involvedObject.name=wrong-node,reason=FailedScheduling | grep -q .
  do sleep 1; done'
timeout 180 sh -c 'until kubectl get pod wrong-image \
  -o jsonpath="{.status.containerStatuses[0].state.waiting.reason}" | grep -q BackOff
  do sleep 1; done'
for p in bad-config memory-hog; do
  timeout 180 sh -c "until kubectl get pod $p \
    -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}' | grep -q BackOff
    do sleep 1; done"
done

kubectl get pods
kubectl get pods -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName

for p in wrong-node wrong-image bad-config memory-hog; do
  echo "== $p"
  bash validation/check.sh "$p"
  echo "exit $?"
done

```

### 2. Khi container chưa từng chạy

```bash
cols='REASON:.reason,FROM:.source.component,NODE:.source.host,MESSAGE:.message'
for p in wrong-node wrong-image; do
  echo "== $p"
  kubectl get events --field-selector involvedObject.name="$p" \
    --sort-by=.metadata.creationTimestamp -o custom-columns="$cols"
done

```

### 3. Khi container đã chạy rồi dừng

```bash
c='.status.containerStatuses[0]'
cols="NAME:.metadata.name,WAITING:$c.state.waiting.reason"
last="LAST:$c.lastState.terminated.reason,EXIT:$c.lastState.terminated.exitCode"
kubectl get pods -o custom-columns="$cols,$last,RESTARTS:$c.restartCount"

kubectl logs bad-config
```

### 4. Một vòng chạy lại của memory-hog

```bash
jp='{.status.containerStatuses[0].restartCount}'
n=$(kubectl get pod memory-hog -o jsonpath="$jp")
end=$((n + 2))
kubectl get pods -l app=memory-hog --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl wait pod/memory-hog --for=jsonpath="$jp"="$end" --timeout=400s >/dev/null
sleep 2; kill $!; cat /tmp/w.txt

bash validation/check.sh memory-hog
```

### 5. Lý do dừng trên node

```bash
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.name=memory-hog |
  awk -F '  +' '{print $5, $6, $4}'
for p in bad-config memory-hog; do
  cid=$(docker exec lab-worker crictl ps -a -q --state exited \
    --label io.kubernetes.pod.name="$p" | head -n 1)
  r=$(docker exec lab-worker crictl inspect -o go-template \
    --template '{{.status.reason}} exitCode={{.status.exitCode}}' "$cid")
  echo "$p: $r"
done

```

### 6. Nâng limit RAM cho memory-hog

```bash
diff manifests/memory-hog.yaml manifests/memory-hog-v2.yaml
kubectl delete pod memory-hog
kubectl apply -f manifests/memory-hog-v2.yaml
kubectl wait pod/memory-hog --for=condition=Ready --timeout=120s

bash validation/check.sh memory-hog
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/troubleshooting.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
