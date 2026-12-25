# Kubernetes · Cấp 1 · Bài 4 · Thực hành: DaemonSet và cơ chế phân bổ pod lên từng node

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 4 · Thực hành: DaemonSet và cơ chế phân bổ pod lên từng node](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-4-thuc-hanh-daemonset-va-co-che-phan-bo-pod-len-t)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 4: DaemonSet và cơ chế phân bổ pod lên từng node](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-4-daemonset-va-co-che-phan-bo-pod-len-tung-node)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-daemonset-placement
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm đang có gì

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/node-agent.yaml
kubectl rollout status daemonset/node-agent --timeout=180s

kubectl get daemonset node-agent
cols=POD:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$cols"
cols=NODE:.metadata.name,UNSCHEDULABLE:.spec.unschedulable,TAINT:.spec.taints[*].key
kubectl get nodes -o custom-columns="$cols,EFFECT:.spec.taints[*].effect"

bash validation/check.sh node-agent
```

### 2. Controller tạo pod ghim node, scheduler gán

```bash
pod=$(kubectl get pods -l app=node-agent --field-selector spec.nodeName=lab-worker -o name)
kubectl delete "$pod"
timeout 60 sh -c 'until kubectl get pods -l app=node-agent \
  --field-selector spec.nodeName=lab-worker -o name | grep -q .; do sleep 1; done'
kubectl wait pods -l app=node-agent --for=condition=Ready --timeout=60s

cols=FROM:.source.component,OBJECT:.involvedObject.name,REASON:.reason,MESSAGE:.message
kubectl get events --sort-by=.metadata.creationTimestamp -o custom-columns="$cols" \
  | grep -E '^FROM|SuccessfulCreate|Scheduled'

pod=$(kubectl get pods -l app=node-agent --field-selector spec.nodeName=lab-worker -o name)
kubectl get "$pod" -o yaml | grep -A 8 '^  affinity:'

```

### 3. Pod DaemonSet lên node đã cordon, pod thường thì không

```bash
kubectl cordon lab-worker2
timeout 60 sh -c 'until kubectl get node lab-worker2 -o jsonpath="{.spec.taints[*].key}" \
  | grep -q unschedulable; do sleep 1; done'
cols=NODE:.metadata.name,UNSCHEDULABLE:.spec.unschedulable,TAINT:.spec.taints[*].key
kubectl get nodes -o custom-columns="$cols,EFFECT:.spec.taints[*].effect"

kubectl apply -f manifests/pinned.yaml
pod=$(kubectl get pods -l app=node-agent --field-selector spec.nodeName=lab-worker2 -o name)
kubectl delete "$pod"
timeout 60 sh -c 'until kubectl get pods -l app=node-agent \
  --field-selector spec.nodeName=lab-worker2 -o name | grep -q .; do sleep 1; done'
kubectl wait pods -l app=node-agent --for=condition=Ready --timeout=60s
kubectl wait pod/pinned --for=condition=PodScheduled=false --timeout=60s
timeout 30 sh -c 'until kubectl get events -o name \
  --field-selector involvedObject.name=pinned,reason=FailedScheduling | grep -q .; do sleep 1; done'

cols=POD:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase
kubectl get pods -o custom-columns="$cols"

sel=involvedObject.name=pinned,reason=FailedScheduling
kubectl get events --field-selector "$sel" -o custom-columns=FROM:.source.component,REASON:.reason
kubectl get events --field-selector "$sel" -o jsonpath='{.items[0].message}' \
  | grep -o -e '^[^:]*' -e '[0-9] node(s) [^,.]*'

bash validation/check.sh node-agent
```

### 4. Toleration do DaemonSet controller thêm

```bash
tpl='{range .spec.tolerations[*]}{.key}{"  "}{.effect}{"  "}{.tolerationSeconds}{"\n"}{end}'
pod=$(kubectl get pods -l app=node-agent --field-selector spec.nodeName=lab-worker2 -o name)
echo "# $pod"; kubectl get "$pod" -o jsonpath="$tpl"
echo "# pod/pinned"; kubectl get pod pinned -o jsonpath="$tpl"

tpl='{{range .metadata.managedFields}}{{.manager}} {{index .fieldsV1 "f:spec"}}{{"\n"}}{{end}}'
kubectl get node lab-worker2 --show-managed-fields -o go-template="$tpl" | grep -v 'no value'

```

### 5. node-agent trên mọi node

```bash
diff manifests/node-agent.yaml manifests/node-agent-all-nodes.yaml
kubectl apply -f manifests/node-agent-all-nodes.yaml
kubectl rollout status daemonset/node-agent --timeout=180s

bash validation/check.sh node-agent
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/daemonset.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
