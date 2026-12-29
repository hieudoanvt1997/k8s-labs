# Kubernetes · Cấp 1 · Bài 29 · Thực hành: Quản lý manifest nhiều môi trường bằng Kustomize

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 29 · Thực hành: Quản lý manifest nhiều môi trường bằng Kustomize](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-29-thuc-hanh-quan-ly-manifest-nhieu-moi-truong-ba)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 29: Quản lý manifest nhiều môi trường bằng Kustomize](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-29-quan-ly-manifest-nhieu-moi-truong-bang-kustomi)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- jq.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-kustomize-overlays
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Base và overlay dựng ra gì, và apply overlay dev

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
find manifests/base manifests/overlays -type f | sort
kubectl kustomize manifests/base > /tmp/base.yaml
kubectl kustomize manifests/overlays/dev > /tmp/dev.yaml
diff -U1 --label base --label dev /tmp/base.yaml /tmp/dev.yaml

bash validation/check.sh manifests/overlays/dev
kubectl apply -k manifests/overlays/dev
kubectl rollout status deployment/dev-web --timeout=120s
kubectl get deployments,pods -L env
kubectl get deployment dev-web -o jsonpath='{.spec.selector.matchLabels}{"\n"}'

bash validation/check.sh manifests/overlays/dev
```

### 2. Overlay prod bị từ chối

```bash
kubectl apply -k manifests/overlays/prod 2>&1
kubectl kustomize manifests/overlays/prod | grep -A7 'containers:'
```

### 3. Khi object trong cụm bị sửa tay

```bash
kubectl scale deployment dev-web --replicas=3
kubectl rollout status deployment/dev-web --timeout=120s

bash validation/check.sh manifests/overlays/dev
kubectl diff -k manifests/overlays/dev
kubectl apply -k manifests/overlays/dev
kubectl wait deployment/dev-web --for=jsonpath='{.status.replicas}'=1 --timeout=60s

bash validation/check.sh manifests/overlays/dev
```

### 4. Khoá trộn nằm ở đâu, và cụm giữ lại gì

```bash
kubectl get --raw /openapi/v3/api/v1 \
  | jq '.components.schemas["io.k8s.api.core.v1.PodSpec"].properties.containers
        | with_entries(select(.key | startswith("x-kubernetes")))'

la='{.metadata.annotations.kubectl\.kubernetes\.io/last-applied-configuration}'
kubectl get deployment dev-web -o jsonpath="$la" \
  | jq -c '{name: .metadata.name, labels: .metadata.labels, replicas: .spec.replicas}'
jp='{range .metadata.managedFields[*]}{.manager} {.operation}{"\n"}{end}'
kubectl get deployment dev-web --show-managed-fields -o jsonpath="$jp" | sort
kubectl get secrets,configmaps

```

### 5. Đưa overlay prod lên

```bash
bash validation/check.sh manifests/overlays/prod
diff manifests/overlays/prod/patch-memory.yaml manifests/solution/prod/patch-memory.yaml
kubectl kustomize manifests/solution/prod | grep -c 'image:'
kubectl kustomize manifests/solution/prod | grep -A5 'resources:'

kubectl apply -k manifests/solution/prod
kubectl rollout status deployment/prod-web --timeout=120s

bash validation/check.sh manifests/solution/prod
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/kustomize.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
