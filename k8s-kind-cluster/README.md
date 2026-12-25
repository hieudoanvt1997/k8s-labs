# Kubernetes · Cấp 0 · Bài 3 · Thực hành: Dựng cụm bằng kind và quản lý context trong kubeconfig

Bài viết của lab này: [Kubernetes · Cấp 0 · Bài 3 · Thực hành: Dựng cụm bằng kind và quản lý context trong kubeconfig](https://heyhieudvt.com/blog/kubectl-chon-cum-va-danh-tinh-qua-current-context-trong-kubeconfig)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 0 · Bài 3: Dựng cụm bằng kind và quản lý context trong kubeconfig](https://heyhieudvt.com/blog/kind-tu-chuyen-current-context-trong-kubeconfig-khi-tao-cum-moi)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- openssl.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-kind-cluster
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Kubeconfig của cụm lab

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl config get-contexts
kubectl config view --minify
kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}{"\n"}'
docker port lab-control-plane 6443/tcp

bash validation/check.sh lab
```

### 2. Dựng cụm thứ hai, pod đi theo current-context

```bash
img=$(docker inspect lab-control-plane --format '{{.Config.Image}}')
kind create cluster --name scratch --image "$img" --wait 120s 2>&1 \
  | grep -E 'Creating|Set kubectl|--context'

kubectl config get-contexts
kubectl wait --for=create serviceaccount/default --timeout=60s > /dev/null
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=120s
kubectl get pod web -o wide

kubectl --context kind-lab get pods
bash validation/check.sh web
```

### 3. Xoá cụm đang chọn, current-context trống

```bash
kind delete cluster --name scratch
kubectl get pods 2>&1 | tail -n 1
kubectl config get-contexts
kubectl config current-context

```

### 4. Chọn lại kind-lab

```bash
kubectl config use-context kind-lab
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=120s
kubectl get pod web -o wide

bash validation/check.sh web
```

### 5. Danh tính nằm trong chứng chỉ

```bash
kubectl config view --minify --raw \
  -o jsonpath='{.users[0].user.client-certificate-data}' \
  | base64 -d | openssl x509 -noout -subject
kubectl auth whoami

```

### 6. Context thứ hai cho cùng cụm

```bash
kubectl config set-context lab-default --cluster=kind-lab --user=kind-lab --namespace=default
kubectl --context lab-default get pods 2>&1
kubectl config current-context

bash validation/check.sh lab-default
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/kind-cluster.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
