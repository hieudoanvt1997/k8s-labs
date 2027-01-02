# Kubernetes · Cấp 2 · Bài 7 · Thực hành: Kiểm soát pod vào và ở lại node bằng taint và toleration

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 7 · Thực hành: Kiểm soát pod vào và ở lại node bằng taint và toleration](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-7-thuc-hanh-taint-va-toleration-de-chan-va-duoi-p)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 7: Kiểm soát pod vào và ở lại node bằng taint và toleration](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-7-taint-va-toleration-de-chan-va-duoi-pod-khoi-no)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-taints-tolerations
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Taint và nhãn của các node

```bash
docker exec lab-control-plane sh -c 'f=/etc/kubernetes/manifests/kube-scheduler.yaml
  sed "s/^\( *\)- kube-scheduler$/&\n\1- --v=10/" "$f" > /tmp/s.yaml && mv /tmp/s.yaml "$f"'
timeout 120 sh -c 'until kubectl get pod -n kube-system kube-scheduler-lab-control-plane \
  -o jsonpath="{.spec.containers[0].command}" 2>/dev/null | grep -q -- --v=10; do sleep 1; done'
kubectl wait -n kube-system --for=condition=Ready pod/kube-scheduler-lab-control-plane \
  --timeout=120s

kubectl label node lab-worker2 dedicated=batch
kubectl apply -f manifests/legacy.yaml
kubectl wait pod/legacy --for=condition=Ready --timeout=180s

nc=NAME:.metadata.name,DEDICATED:.metadata.labels.dedicated
nc=$nc,TAINT:.spec.taints[*].key,EFFECT:.spec.taints[*].effect
kubectl get nodes -o custom-columns="$nc"
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 2. Đặt taint NoSchedule

```bash
kubectl taint node lab-worker2 dedicated=batch:NoSchedule
kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 3. Pod batch có toleration

```bash
kubectl apply -f manifests/batch.yaml
kubectl rollout status deployment/batch --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

f='%-12s %-32s %5s\n'
kubectl logs -n kube-system kube-scheduler-lab-control-plane \
  | grep -E '(Plugin scored node|final score) for pod" pod="lab/batch-' \
  | sed -E 's/.* plugin="([^"]+)" node="([^"]+)" score=([0-9-]+).*/\2 \1 \3/' \
  | sed -E 's/.* node="([^"]+)" score=([0-9-]+).*/\1 TOTAL \2/' \
  | awk -v f="$f" 'BEGIN {printf f, "NODE", "PLUGIN", "SCORE"} {printf f, $1, $2, $3}'

bash validation/check.sh
```

### 4. Thêm nodeSelector cho batch

```bash
diff -u --label batch.yaml --label batch-v2.yaml \
  manifests/batch.yaml manifests/batch-v2.yaml

old=$(kubectl get pods -l app=batch -o name)
kubectl apply -f manifests/batch-v2.yaml
kubectl rollout status deployment/batch --timeout=120s >/dev/null
kubectl wait --for=delete $old --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

bash validation/check.sh
```

### 5. Đặt taint NoExecute

```bash
kubectl apply -f manifests/grace.yaml
kubectl wait pod/grace --for=condition=Ready --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

: > /tmp/w.txt
kubectl get pods --watch-only --output-watch-events >> /tmp/w.txt &
sleep 2
date +'%T  taint NoExecute' >> /tmp/w.txt
kubectl taint node lab-worker2 dedicated=batch:NoExecute >/dev/null
kubectl wait --for=delete pod/legacy --timeout=60s >/dev/null
date +'%T  legacy deleted' >> /tmp/w.txt
kubectl wait --for=delete pod/grace --timeout=120s >/dev/null
date +'%T  grace deleted' >> /tmp/w.txt
sleep 1; kill $!
awk '/^[0-9]/ {print; next} {printf "%-9s %-7s %-6s %s\n", $1, $2, $3, $4}' /tmp/w.txt

pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$pc"

```

### 6. Thành phần xoá pod và toleration có sẵn

```bash
ec=TIME:.firstTimestamp,REASON:.reason,FROM:.source.component,MESSAGE:.message
kubectl get events --field-selector reason=TaintManagerEviction \
  --sort-by=.firstTimestamp -o custom-columns="$ec"

pod=$(kubectl get pods -l app=batch -o name)
t='{range .spec.tolerations[*]}{.key}|{.operator}|{.value}|'
t="$t"'{.effect}|{.tolerationSeconds}{"\n"}{end}'
f='%-32s %-9s %-6s %-10s %s\n'
kubectl get "$pod" -o jsonpath="$t" \
  | awk -F'|' -v f="$f" 'BEGIN {printf f, "KEY", "OPERATOR", "VALUE", "EFFECT", "SECONDS"}
    {printf f, $1, $2, $3, $4, $5}' \
  | sed 's/ *$//'

```

### 7. Deployment etl không vào được node dành riêng

```bash
kubectl apply -f manifests/etl.yaml
timeout 60 sh -c 'until kubectl get pods -l app=etl \
  -o jsonpath="{.items[*].status.conditions[*].reason}" | grep -q Unschedulable; do sleep 1; done'

bash validation/check.sh
diff -u --label etl.yaml --label etl-v2.yaml \
  manifests/etl.yaml manifests/etl-v2.yaml

kubectl apply -f manifests/etl-v2.yaml
kubectl rollout status deployment/etl --timeout=120s >/dev/null
pc=NAME:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -l app=etl -o custom-columns="$pc"

bash validation/check.sh
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/dedicated.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
