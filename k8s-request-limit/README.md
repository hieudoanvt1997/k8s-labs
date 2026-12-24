# Scheduler xếp pod theo request, kernel cưỡng chế limit qua cgroup

Bài viết của lab này: [Scheduler xếp pod theo request, kernel cưỡng chế limit qua cgroup](https://heyhieudvt.com/blog/scheduler-xep-pod-theo-request-kernel-cuong-che-limit-qua-cgroup)

Bản ngắn cùng chủ đề: [Scheduler chỉ cộng requests, kernel cưỡng chế limits qua cgroup](https://heyhieudvt.com/blog/scheduler-chi-cong-requests-kernel-cuong-che-limits-qua-cgroup)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-request-limit
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Request lớn hơn mọi node, pod nằm Pending

```bash
kubectl apply -f manifests/api.yaml
for i in $(seq 60); do [ -n "$(kubectl get events --field-selector reason=FailedScheduling -o name)" ] && exit 0; sleep 1; done; exit 1
kubectl get pods -l app=api -o wide
kubectl get nodes -o custom-columns=\
NAME:.metadata.name,CPU:.status.allocatable.cpu,MEMORY:.status.allocatable.memory

kubectl get events --field-selector reason=FailedScheduling \
  -o custom-columns=FROM:.reportingComponent,MESSAGE:.message

bash validation/check.sh scheduled
```

### 2. Hạ request, limit 64 vẫn được xếp

```bash
kubectl set resources deployment api --requests=cpu=100m
kubectl rollout status deployment/api --timeout=120s
for i in $(seq 30); do [ "$(kubectl get pods -l app=api -o name | wc -l)" = 1 ] && exit 0; sleep 1; done; exit 1
kubectl get events --field-selector reason=Scheduled \
  -o custom-columns=FROM:.reportingComponent,MESSAGE:.message

node=$(kubectl get pods -l app=api -o jsonpath='{.items[0].spec.nodeName}')
echo "node: $node"
kubectl describe node "$node" | sed -n '/^Allocated resources/,/^  memory/p'

bash validation/check.sh scheduled
```

### 3. Vượt limit CPU là chờ, không bị dừng

```bash
kubectl exec deployment/api -- sh /opt/lab/cpu-usage.sh 10
kubectl set resources deployment api --limits=cpu=200m
kubectl rollout status deployment/api --timeout=120s
for i in $(seq 60); do [ "$(kubectl get pods -l app=api -o name | wc -l)" = 1 ] && exit 0; sleep 1; done; exit 1
kubectl exec deployment/api -- sh /opt/lab/cpu-usage.sh 10
bash validation/check.sh limited
```

### 4. Limit và request trong file cgroup

```bash
kubectl exec deployment/api -- sh -c 'cd /sys/fs/cgroup && \
  grep -H . cpu.max cpu.weight memory.max memory.min memory.oom.group'

```

### 5. Vượt limit RAM, container bị OOMKilled

```bash
kubectl apply -f manifests/cache.yaml
kubectl wait pod/cache --timeout=120s --for=jsonpath='{.status.phase}'=Failed
kubectl get pod cache -o custom-columns=\
NAME:.metadata.name,PHASE:.status.phase,\
REASON:.status.containerStatuses[0].state.terminated.reason,\
EXIT:.status.containerStatuses[0].state.terminated.exitCode

bash validation/check.sh cache
```

### 6. Nâng limit RAM, pod cache chạy tiếp

```bash
kubectl delete pod cache
sed 's/memory: 64Mi/memory: 256Mi/' manifests/cache.yaml | kubectl apply --filename -

for i in $(seq 60); do kubectl logs cache 2>/dev/null | grep -q '^loaded' && exit 0; sleep 1; done; exit 1
bash validation/check.sh cache
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/request-limit.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
