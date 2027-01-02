# Vì sao revision 1 biến mất khỏi lịch sử sau kubectl rollout undo?

Bài viết của lab này: [Vì sao revision 1 biến mất khỏi lịch sử sau kubectl rollout undo?](https://heyhieudvt.com/blog/vi-sao-kubectl-rollout-undo-cap-revision-moi-thay-vi-ve-so-cu)

Bản ngắn cùng chủ đề: [rollout undo chép pod template cũ, ReplicaSet nhận số revision mới](https://heyhieudvt.com/blog/rollout-undo-chep-pod-template-cu-replicaset-nhan-so-revision-moi)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-rollout-undo
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Hai bản, hai ReplicaSet, hai số

```bash
kubectl apply -f manifests/web-v1.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl apply -f manifests/web-v2.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl rollout history deployment/web
bash validation/check.sh v1
```

### 2. Undo là một PATCH vào Deployment

```bash
kubectl rollout undo deployment/web -v=6 2>&1 \
  | sed -nE -e 's#.*verb="([A-Z]+)" url="https://[^/]+([^"?]*).*#\1 \2#p' \
      -e 's#^.*\] (GET|PATCH|POST|PUT) https://[^/ ]+([^ ?]*).*$#\1 \2#p' \
      -e '/rolled back/p' \
  | grep -E 'namespaces/|rolled back'

```

### 3. Không có event DeploymentRollback

```bash
kubectl rollout status deployment/web --timeout=120s
kubectl get events \
  --field-selector involvedObject.kind=Deployment,involvedObject.name=web \
  -o custom-columns=FROM:.source.component,TYPE:.type,REASON:.reason \
  | { IFS= read -r h; echo "$h"; sort -u; }

```

### 4. Revision 1 biến khỏi history

```bash
kubectl rollout history deployment/web
```

### 5. Deployment controller dùng lại ReplicaSet v1

```bash
kubectl get rs -l app=web --sort-by=.metadata.creationTimestamp -o custom-columns=\
'NAME:.metadata.name',\
'APP_VERSION:.spec.template.spec.containers[0].env[0].value',\
'REVISION:.metadata.annotations.deployment\.kubernetes\.io/revision',\
'HISTORY:.metadata.annotations.deployment\.kubernetes\.io/revision-history',\
'REPLICAS:.spec.replicas'

bash validation/check.sh v1
```

### 6. Undo lần hai quay về bản vừa bỏ

```bash
kubectl rollout undo deployment/web
kubectl rollout status deployment/web --timeout=120s
kubectl get deployment web -o custom-columns=\
'REVISION:.metadata.annotations.deployment\.kubernetes\.io/revision',\
'APP_VERSION:.spec.template.spec.containers[0].env[0].value',\
'CHANGE-CAUSE:.metadata.annotations.kubernetes\.io/change-cause'

```

### 7. Số cũ không gọi được nữa

```bash
kubectl rollout undo deployment/web --to-revision=1
```

### 8. revision-history cho biết bản cũ đang mang số nào

```bash
kubectl get rs -l app=web --sort-by=.metadata.creationTimestamp -o custom-columns=\
'NAME:.metadata.name',\
'APP_VERSION:.spec.template.spec.containers[0].env[0].value',\
'REVISION:.metadata.annotations.deployment\.kubernetes\.io/revision',\
'HISTORY:.metadata.annotations.deployment\.kubernetes\.io/revision-history',\
'REPLICAS:.spec.replicas'

```

### 9. Quay về v1 bằng số đang hiện

```bash
kubectl rollout undo deployment/web --to-revision=3
kubectl rollout status deployment/web --timeout=120s
bash validation/check.sh v1
kubectl get rs -l app=web --sort-by=.metadata.creationTimestamp -o custom-columns=\
'NAME:.metadata.name',\
'APP_VERSION:.spec.template.spec.containers[0].env[0].value',\
'REVISION:.metadata.annotations.deployment\.kubernetes\.io/revision',\
'HISTORY:.metadata.annotations.deployment\.kubernetes\.io/revision-history',\
'REPLICAS:.spec.replicas'

```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/rollout-undo.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
