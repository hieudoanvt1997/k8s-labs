# Vì sao RBAC chặn kubectl get pods khi Role đã có verb get?

Bài viết của lab này: [Vì sao RBAC chặn kubectl get pods khi Role đã có verb get?](https://heyhieudvt.com/blog/vi-sao-rbac-chan-kubectl-get-pods-khi-role-da-co-verb-get)

Bản ngắn cùng chủ đề: [Role có verb get, vì sao kubectl get pods lại cần quyền list?](https://heyhieudvt.com/blog/role-co-verb-get-vi-sao-kubectl-get-pods-lai-can-quyen-list)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-rbac-get-list
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. auth can-i --list cho biết Role thật sự cấp gì

```bash
kubectl apply -f manifests/pods.yaml
kubectl apply -f manifests/configmaps.yaml
kubectl apply -f manifests/role-get.yaml
for i in $(seq 30); do kubectl auth can-i get pods/web --as=dev >/dev/null && break; sleep 1; done
kubectl auth can-i --list --as=dev | grep -E '^Resources|^pods'
```

### 2. Role chỉ có get, kubectl get pods bị từ chối

```bash
kubectl get pod web --as=dev -o name
kubectl get pods --as=dev
```

### 3. Đường dẫn của request quyết định verb

```bash
{ kubectl get pod web --as=dev -v=6; kubectl get pods --as=dev -v=6; } 2>&1 \
  | sed -nE \
    -e 's#.*verb="([A-Z]+)" url="https://[^/"]+([^"]*)" status="([0-9]+)[^"]*".*#\1 \2 \3#p' \
    -e 's#^.*\] (GET|POST|PUT|PATCH|DELETE) https://[^/ ]+([^ ]*) ([0-9]{3}) .*$#\1 \2 \3#p' \
  | grep 'namespaces/'

```

### 4. Thêm verb list là liệt kê được

```bash
bash validation/check.sh dev
kubectl apply -f manifests/role-get-list.yaml
for i in $(seq 30); do kubectl auth can-i list pods --as=dev >/dev/null && break; sleep 1; done
kubectl get pods --as=dev -o name
bash validation/check.sh dev
```

### 5. List lộ nội dung Secret dù get bị chặn

```bash
kubectl create secret generic db-pass --from-literal=password=s3cr3t
kubectl apply -f manifests/role-list-secret.yaml
for i in $(seq 30); do kubectl auth can-i list secrets --as=dev >/dev/null && break; sleep 1; done
kubectl get secret db-pass --as=dev
kubectl get secrets --as=dev \
  -o jsonpath='{.items[?(@.metadata.name=="db-pass")].data.password}' | base64 -d; echo

```

### 6. resourceNames chỉ khớp request mang tên

```bash
kubectl apply -f manifests/role-qa.yaml
for i in $(seq 30); do kubectl auth can-i get pods/web --as=qa >/dev/null && break; sleep 1; done
kubectl get pods --as=qa
kubectl get pods --as=qa --field-selector metadata.name=web -o name
```

### 7. Role chỉ cho đọc đúng một ConfigMap

```bash
bash validation/check.sh app-config
kubectl apply -f manifests/role-app-config.yaml
for i in $(seq 30); do
  kubectl auth can-i get configmaps/app-config --as=support >/dev/null && break; sleep 1
done

kubectl get configmaps --as=support --field-selector metadata.name=app-config -o name
bash validation/check.sh app-config
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/rbac-get-list.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
