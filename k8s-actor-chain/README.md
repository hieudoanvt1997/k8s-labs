# spec.nodeName và event cho biết pod đang chờ scheduler hay kubelet

Bài viết của lab này: [spec.nodeName và event cho biết pod đang chờ scheduler hay kubelet](https://heyhieudvt.com/blog/ai-lam-viec-gi-va-khi-hong-thi-doc-log-cua-ai)

Bản ngắn cùng chủ đề: [Pod không chạy: chưa có node là kẹt ở scheduler, có node là ở kubelet](https://heyhieudvt.com/blog/pod-khong-chay-chua-co-node-la-ket-o-scheduler-co-node-la-o-kubelet)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-actor-chain
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Chuỗi có tên

```bash
kubectl apply -f manifests/web.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get events --sort-by=.metadata.creationTimestamp \
  -o custom-columns=SOURCE:.source.component,OBJECT:.involvedObject.name,REASON:.reason

```

### 2. Hai pod, hai tầng hỏng

```bash
kubectl apply -f manifests/image-pull-fails.yaml
kubectl apply -f manifests/unschedulable.yaml
kubectl wait pod -l app=pull-fail --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].state.waiting.reason}'=ImagePullBackOff

kubectl get pods
```

### 3. Pod đã có node chưa, ai đang báo lỗi

```bash
kubectl get pods \
  -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName,PHASE:.status.phase

kubectl get events --field-selector type!=Normal \
  --sort-by=.metadata.creationTimestamp \
  -o custom-columns=SOURCE:.source.component,OBJECT:.involvedObject.name,REASON:.reason

bash validation/check.sh sched-fail
```

### 4. Sửa đúng tầng scheduler

```bash
kubectl set resources deployment sched-fail --requests=cpu=10m
kubectl rollout status deployment/sched-fail --timeout=120s
for i in $(seq 30); do [ "$(kubectl get pods -l app=sched-fail -o name | wc -l)" = 1 ] && exit 0; sleep 1; done; exit 1
pod=$(kubectl get pods -l app=sched-fail -o jsonpath='{.items[0].metadata.name}')
kubectl get events --field-selector involvedObject.name="$pod" \
  --sort-by=.metadata.creationTimestamp \
  -o custom-columns=SOURCE:.source.component,OBJECT:.involvedObject.name,REASON:.reason

bash validation/check.sh sched-fail
```

### 5. Sửa đúng tầng kubelet

```bash
bash validation/check.sh pull-fail
kubectl set image deployment/pull-fail \
  web=nginx@sha256:c15da6c91de8d2f436196f3a768483ad32c258ed4e1beb3d367a27ed67253e66

kubectl rollout status deployment/pull-fail --timeout=120s
bash validation/check.sh pull-fail
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/actor-chain.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
