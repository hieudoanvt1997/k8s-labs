# Node thiếu RAM: kubelet evict theo mức vượt request, không theo QoS

Bài viết của lab này: [Node thiếu RAM: kubelet evict theo mức vượt request, không theo QoS](https://heyhieudvt.com/blog/node-thieu-ram-kubelet-evict-theo-muc-vuot-request-khong-theo-qos)

Bản ngắn cùng chủ đề: [Node thiếu RAM: kubelet eviction xếp pod theo phần vượt request](https://heyhieudvt.com/blog/node-thieu-ram-kubelet-eviction-xep-pod-theo-phan-vuot-request)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- jq.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-qos-eviction
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Ba pod, ba QoS class, ba mức oom_score_adj

```bash
kubectl apply -f manifests/pods.yaml
kubectl wait --for=condition=Ready pod/steady pod/idle pod/hungry --timeout=120s
kubectl get pods -o custom-columns=\
NAME:.metadata.name,NODE:.spec.nodeName,QOS:.status.qosClass,\
MEM_REQ:.spec.containers[0].resources.requests.memory,\
MEM_LIM:.spec.containers[0].resources.limits.memory,STATUS:.status.phase

echo "steady $(kubectl exec steady -- cat /proc/1/oom_score_adj)"
echo "idle   $(kubectl exec idle -- cat /proc/1/oom_score_adj)"
echo "hungry $(kubectl exec hungry -- cat /proc/1/oom_score_adj)"

bash validation/check.sh ready
```

### 2. Ngưỡng eviction RAM của kubelet trên lab-worker

```bash
bash validation/node-memory.sh lab-worker
bash validation/set-eviction-threshold.sh lab-worker 500
docker exec lab-worker grep -A4 '^evictionHard:' /var/lib/kubelet/config.yaml
```

### 3. kubelet đẩy hungry ra khi node xuống dưới ngưỡng

```bash
kubectl exec hungry -- touch /tmp/load
kubectl wait pod/hungry --for=jsonpath='{.status.phase}'=Failed --timeout=180s
bash validation/reset-eviction-threshold.sh lab-worker
sel=involvedObject.name=hungry,reason!=Pulling,reason!=Pulled,reason!=TaintManagerEviction
kubectl get events --field-selector "$sel" --sort-by=.metadata.creationTimestamp \
  -o custom-columns=REASON:.reason,FROM:.reportingComponent,MESSAGE:.message

bash validation/check.sh evicted
```

### 4. Pod dùng không quá request đứng cuối hàng

```bash
bash validation/wait-node-stats.sh lab-worker
bash validation/set-eviction-threshold.sh lab-worker 500
kubectl apply -f manifests/filler.yaml
kubectl wait --for=condition=Ready pod/filler --timeout=120s
bash validation/wait-node-stats.sh lab-worker
kubectl exec filler -- touch /tmp/load
bash validation/wait-evicted.sh idle
bash validation/reset-eviction-threshold.sh lab-worker
kubectl get events --field-selector reason=Evicted \
  --sort-by=.firstTimestamp \
  -o custom-columns=FIRST:.firstTimestamp,POD:.involvedObject.name,MESSAGE:.message

kubectl get pods -o custom-columns=\
NAME:.metadata.name,QOS:.status.qosClass,PHASE:.status.phase,REASON:.status.reason

bash validation/check.sh ranking
```

### 5. Đưa pod worker vào class Guaranteed

```bash
kubectl apply -f manifests/worker.yaml
bash validation/check.sh guaranteed
kubectl delete pod worker
kubectl set resources -f manifests/worker.yaml --local --limits=cpu=50m -o yaml \
  | kubectl apply -f -

kubectl wait --for=condition=Ready pod/worker --timeout=120s
bash validation/check.sh guaranteed
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/qos-eviction.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
