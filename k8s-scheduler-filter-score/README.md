# Kubernetes · Cấp 2 · Bài 2 · Thực hành: Cách scheduler chọn node và đọc lý do pod Pending

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 2 · Thực hành: Cách scheduler chọn node và đọc lý do pod Pending](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-2-thuc-hanh-cach-scheduler-chon-node-va-doc-ly-do)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 2: Cách scheduler chọn node và đọc lý do pod Pending](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-2-cach-scheduler-chon-node-va-doc-ly-do-pod-pendi)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-scheduler-filter-score
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm có gì trước khi xếp pod

```bash
docker exec lab-control-plane sh -c 'f=/etc/kubernetes/manifests/kube-scheduler.yaml
  sed "s/^\( *\)- kube-scheduler$/&\n\1- --v=10/" "$f" > /tmp/s.yaml && mv /tmp/s.yaml "$f"'
timeout 120 sh -c 'until kubectl get pod -n kube-system kube-scheduler-lab-control-plane \
  -o jsonpath="{.spec.containers[0].command}" 2>/dev/null | grep -q -- --v=10; do sleep 1; done'
kubectl wait -n kube-system --for=condition=Ready pod/kube-scheduler-lab-control-plane \
  --timeout=120s

kubectl apply -f manifests/cache.yaml
kubectl wait pod/cache --for=condition=Ready --timeout=180s

timeout 60 sh -c 'until kubectl get node lab-worker -o jsonpath="{.status.images[*].names}" \
  | grep -q c15da6c91de8; do sleep 1; done'

nc=NAME:.metadata.name,CPU:.status.allocatable.cpu
kubectl get nodes -o custom-columns="$nc,TAINT:.spec.taints[*].key,EFFECT:.spec.taints[*].effect"
pc=NAME:.metadata.name,CPU:.spec.containers[0].resources.requests.cpu
kubectl get pods -o custom-columns="$pc,NODE:.spec.nodeName,STATUS:.status.phase"

for n in lab-worker lab-worker2; do
  kubectl describe node "$n" | awk -v n="$n" '/^  cpu +[0-9]/ {print n, "cpu requests", $2, $3}'
done

bash validation/check.sh
```

### 2. Scheduler chấm điểm hai worker

```bash
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=120s
pc=NAME:.metadata.name,CPU:.spec.containers[0].resources.requests.cpu
kubectl get pods -o custom-columns="$pc,NODE:.spec.nodeName,STATUS:.status.phase"

f='%-12s %-32s %5s\n'
kubectl logs -n kube-system kube-scheduler-lab-control-plane \
  | grep -E '(Plugin scored node|final score) for pod" pod="lab/web"' \
  | sed -E 's/.* plugin="([^"]+)" node="([^"]+)" score=([0-9-]+).*/\2 \1 \3/' \
  | sed -E 's/.* node="([^"]+)" score=([0-9-]+).*/\1 TOTAL \2/' \
  | awk -v f="$f" 'BEGIN {printf f, "NODE", "PLUGIN", "SCORE"} {printf f, $1, $2, $3}'

```

### 3. Pod batch không có node

```bash
kubectl apply -f manifests/batch.yaml
kubectl wait pod/batch --for=condition=PodScheduled=False --timeout=60s

timeout 60 sh -c 'until kubectl get events -o name \
  --field-selector involvedObject.name=batch,reason=FailedScheduling | grep -q .; do sleep 1; done'

kubectl describe pod batch | sed -n '/^Events:/,$p'
pc=NAME:.metadata.name,CPU:.spec.containers[0].resources.requests.cpu
kubectl get pods -o custom-columns="$pc,NODE:.spec.nodeName,STATUS:.status.phase"
q='{range .status.conditions[*]}{.type}={.status} {.reason}{"\n"}{end}'
kubectl get pod batch -o jsonpath="$q"
kubectl get pod batch -o jsonpath='{.status.conditions[0].message}' \
  | sed -E 's/(available:|,|\.) /\1\n  /g'
echo

bash validation/check.sh
```

### 4. Xoá cache rồi xem batch

```bash
kubectl get pods -l app=batch -o wide --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl delete pod cache
kubectl wait pod/batch --for=condition=Ready --timeout=120s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

bash validation/check.sh
```

### 5. Hàng đợi của scheduler

```bash
kubectl logs -n kube-system kube-scheduler-lab-control-plane > /tmp/scheduler.log
grep 'pod="lab/batch"' /tmp/scheduler.log \
  | grep -E 'Attempting to schedule|no fit|internal scheduling queue|was deleted|bound pod' \
  | sed -E 's/^I[0-9]{4} ([0-9:]{8})[^]]*\] /\1 /; s/ err=".*"//'
printf 'score lines for batch: '
grep -c 'Plugin scored node for pod" pod="lab/batch"' /tmp/scheduler.log || true

```

### 6. Deployment agent còn một pod không có node

```bash
kubectl apply -f manifests/agent.yaml
timeout 60 sh -c 'until kubectl get pods -l app=agent \
  -o jsonpath="{.items[*].status.conditions[*].reason}" | grep -q Unschedulable; do sleep 1; done'

bash validation/check.sh
sed 's/replicas: 3/replicas: 2/' manifests/agent.yaml | kubectl apply -f -
kubectl rollout status deployment/agent --timeout=120s

bash validation/check.sh
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/placement.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
