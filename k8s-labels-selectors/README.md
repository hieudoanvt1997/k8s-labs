# Đổi một nhãn và pod rời khỏi controller đang quản nó

Bài viết của lab này: [Đổi một nhãn và pod rời khỏi controller đang quản nó](https://heyhieudvt.com/blog/doi-mot-nhan-va-pod-roi-khoi-controller-dang-quan-no)

Bản ngắn cùng chủ đề: [Chủ của pod nằm ở ownerReferences, nhãn chỉ chọn ứng viên](https://heyhieudvt.com/blog/chu-cua-pod-nam-o-ownerreferences-nhan-chi-chon-ung-vien)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-labels-selectors
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Năm pod, hai chủ

```bash
kubectl apply -f manifests/two-deployments.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=2 deploy/web-a --timeout=120s &&
  kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web-b --timeout=120s
kubectl get pods -l app=web -o custom-columns=\
POD:.metadata.name,APP:.metadata.labels.app,\
HASH:.metadata.labels.pod-template-hash,OWNER:.metadata.ownerReferences[0].name
```

### 2. Selector bạn không viết ra

```bash
kubectl get deploy,rs -l app=web -o custom-columns=\
KIND:.kind,NAME:.metadata.name,SELECTOR:.spec.selector.matchLabels
bash validation/check.sh managed
```

### 3. Pod mang đúng nhãn không bị nhận nuôi

```bash
kubectl apply -f manifests/pod-stray.yaml
kubectl wait --for=condition=Ready pod/stray --timeout=120s
kubectl get pods -l app=web -o custom-columns=\
POD:.metadata.name,HASH:.metadata.labels.pod-template-hash,\
OWNER:.metadata.ownerReferences[0].name
bash validation/check.sh stray
```

### 4. Đổi một nhãn, hai chuyện xảy ra

```bash
pod=$(kubectl get pods -l app=web -o name | grep web-a | head -1)
kubectl label "$pod" app=relabeled --overwrite
for i in $(seq 60); do
  o=$(kubectl get pods -l app=relabeled \
    -o jsonpath='{.items[0].metadata.ownerReferences}' 2>/dev/null)
  f=$(kubectl get pods -l app=relabeled -o name | wc -l)
  n=$(kubectl get pods -l app=web -o jsonpath='{range .items[*]}{.metadata.ownerReferences[0].name}/{.status.containerStatuses[0].ready}{"\n"}{end}' \
    | grep -c '^web-a-.*/true$')
  [ "$f" -eq 1 ] && [ -z "$o" ] && [ "$n" -eq 2 ] && exit 0
  sleep 1
done
exit 1

kubectl get pods -o custom-columns=\
POD:.metadata.name,APP:.metadata.labels.app,OWNER:.metadata.ownerReferences[0].name
bash validation/check.sh managed
```

### 5. Đổi nhãn về, ReplicaSet nhận lại pod

```bash
kubectl label pods -l app=relabeled app=web --overwrite
for i in $(seq 60); do
  s=$(kubectl get pods -l app=web -o jsonpath='{range .items[*]}{.metadata.ownerReferences[0].name}/{.metadata.deletionTimestamp}/{.status.containerStatuses[0].ready}{"\n"}{end}')
  a=$(printf '%s\n' "$s" | grep -c '^web-a-.*//true$')
  b=$(printf '%s\n' "$s" | grep -c '^web-b-.*//true$')
  t=$(printf '%s\n' "$s" | grep -c .)
  [ "$a" -eq 2 ] && [ "$b" -eq 3 ] && [ "$t" -eq 6 ] && exit 0
  sleep 1
done
exit 1

bash validation/check.sh managed
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/labels-selectors.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
