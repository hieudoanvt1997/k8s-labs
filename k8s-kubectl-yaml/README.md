# Kubernetes · Cấp 0 · Bài 4 · Thực hành: Quản lý object với kubectl create, apply, edit và explain

Bài viết của lab này: [Kubernetes · Cấp 0 · Bài 4 · Thực hành: Quản lý object với kubectl create, apply, edit và explain](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-4-thuc-hanh-quan-ly-object-voi-kubectl-create-app)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 0 · Bài 4: Quản lý object với kubectl create, apply, edit và explain](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-4-quan-ly-object-voi-kubectl-create-apply-edit-va)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-kubectl-yaml
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. create và apply khi object đã có

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl get pods
bash validation/check.sh web
kubectl create -f manifests/web.yaml
kubectl create -f manifests/web.yaml
kubectl apply -f manifests/web.yaml 2>&1
kubectl apply -f manifests/web.yaml

bash validation/check.sh web
kubectl wait pod/web --for=condition=Ready --timeout=120s
```

### 2. Bản ghi last-applied và trường bị bỏ khỏi file

```bash
kubectl get pod web -o yaml | grep -A2 'annotations:'
diff manifests/web.yaml manifests/web-v2.yaml
kubectl apply -f manifests/web-v2.yaml
kubectl get pod web --show-labels

```

### 3. kubectl edit rồi apply lại file

```bash
KUBE_EDITOR="sed -i 's/track: stable/track: hotfix/'" kubectl edit pod web
kubectl get pod web --show-labels

bash validation/check.sh v2
kubectl apply view-last-applied pod web | grep -A2 '^  labels:'
bash validation/who-wrote.sh pod/web
kubectl apply -f manifests/web-v2.yaml
kubectl get pod web --show-labels

bash validation/check.sh v2
```

### 4. managedFields ghi ai đã sửa phần nào

```bash
bash validation/who-wrote.sh pod/web
```

### 5. unknown field và kubectl explain

```bash
kubectl apply -f manifests/api.yaml
kubectl explain pod.spec.containers.ports --recursive
```

### 6. Sửa pod api

```bash
fix='s/- port: 80/- name: http\n          containerPort: 80/'
sed "$fix" manifests/api.yaml | grep -A2 'ports:'
sed "$fix" manifests/api.yaml | kubectl apply -f -
kubectl wait pod/api --for=condition=Ready --timeout=120s

bash validation/check.sh api
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/kubectl-yaml.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
