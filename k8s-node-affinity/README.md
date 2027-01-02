# Kubernetes · Cấp 2 · Bài 6 · Thực hành: Cách chọn node cho pod bằng nodeSelector và nodeAffinity

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 6 · Thực hành: Cách chọn node cho pod bằng nodeSelector và nodeAffinity](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-6-thuc-hanh-cach-chon-node-cho-pod-bang-nodeselec)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 6: Cách chọn node cho pod bằng nodeSelector và nodeAffinity](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-6-cach-chon-node-cho-pod-bang-nodeselector-va-nod)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-node-affinity
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Nhãn của node và chỗ của pod web

```bash
docker exec lab-control-plane sh -c 'f=/etc/kubernetes/manifests/kube-scheduler.yaml
  sed "s/^\( *\)- kube-scheduler$/&\n\1- --v=10/" "$f" > /tmp/s.yaml && mv /tmp/s.yaml "$f"'
timeout 120 sh -c 'until kubectl get pod -n kube-system kube-scheduler-lab-control-plane \
  -o jsonpath="{.spec.containers[0].command}" 2>/dev/null | grep -q -- --v=10; do sleep 1; done'
kubectl wait -n kube-system --for=condition=Ready pod/kube-scheduler-lab-control-plane \
  --timeout=120s

kubectl label node lab-worker disk=ssd pool=web
kubectl label node lab-worker2 disk=hdd

kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=180s

kubectl get nodes -L disk,pool
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 2. Pod fast đòi disk=nvme

```bash
kubectl apply -f manifests/fast.yaml
kubectl wait pod/fast --for=condition=PodScheduled=False --timeout=60s

pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"
kubectl get pod fast -o jsonpath='{.status.conditions[0].message}' \
  | sed -E 's/(available:|,|\.) /\1\n  /g'
echo

bash validation/check.sh
```

### 3. Pod prefer thích disk=ssd

```bash
kubectl apply -f manifests/prefer.yaml
kubectl wait pod/prefer --for=condition=Ready --timeout=120s
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

f='%-12s %-32s %5s\n'
kubectl logs -n kube-system kube-scheduler-lab-control-plane \
  | grep -E '(Plugin scored node|final score) for pod" pod="lab/prefer"' \
  | sed -E 's/.* plugin="([^"]+)" node="([^"]+)" score=([0-9-]+).*/\2 \1 \3/' \
  | sed -E 's/.* node="([^"]+)" score=([0-9-]+).*/\1 TOTAL \2/' \
  | awk -v f="$f" 'BEGIN {printf f, "NODE", "PLUGIN", "SCORE"} {printf f, $1, $2, $3}'

```

### 4. Đổi nhãn của hai worker

```bash
kubectl get pods -o wide --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl label node lab-worker pool-
kubectl label node lab-worker2 pool=web
kubectl label node lab-worker2 disk=nvme --overwrite
kubectl wait pod/fast --for=condition=Ready --timeout=120s >/dev/null
sleep 2; kill $!; cat /tmp/w.txt

kubectl get nodes -L disk,pool
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 5. rollout restart theo nhãn mới

```bash
old=$(kubectl get pods -l app=web -o name)
kubectl rollout restart deployment/web
kubectl rollout status deployment/web --timeout=120s >/dev/null
kubectl wait --for=delete $old --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 6. Queueing hint của NodeAffinity

```bash
kubectl logs -n kube-system kube-scheduler-lab-control-plane > /tmp/scheduler.log
grep 'pod="lab/fast"' /tmp/scheduler.log \
  | grep -E 'Attempting to schedule|no fit|NodeAffinity|internal scheduling queue|bound pod' \
  | sed -E 's/^I[0-9]{4} ([0-9:]{8})[^]]*\] /\1 /; s/ err=".*"//'

```

### 7. Kubelet kiểm nhãn lúc nhận pod

```bash
kubectl apply -f manifests/direct.yaml
kubectl wait pod/direct --for=jsonpath='{.status.phase}'=Failed --timeout=60s >/dev/null
cols=NAME:.metadata.name,NODE:.spec.nodeName,PHASE:.status.phase,REASON:.status.reason
kubectl get pod direct -o custom-columns="$cols"
kubectl get pod direct -o jsonpath='{.status.message}{"\n"}'

timeout 60 sh -c 'until kubectl get events -o name \
  --field-selector involvedObject.name=direct | grep -q .; do sleep 1; done'
ec=REASON:.reason,FROM:.reportingComponent,HOST:.source.host,MESSAGE:.message
kubectl get events --field-selector involvedObject.name=direct -o custom-columns="$ec"

kubectl delete pod direct
```

### 8. Deployment report không có node

```bash
kubectl apply -f manifests/report.yaml
timeout 60 sh -c 'until kubectl get pods -l app=report \
  -o jsonpath="{.items[*].status.conditions[*].reason}" | grep -q Unschedulable; do sleep 1; done'

bash validation/check.sh
diff -u --label report.yaml --label report-v2.yaml \
  manifests/report.yaml manifests/report-v2.yaml

kubectl apply -f manifests/report-v2.yaml
kubectl rollout status deployment/report --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -l app=report -o custom-columns="$pc"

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
