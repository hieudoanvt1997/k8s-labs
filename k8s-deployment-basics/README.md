# kubectl apply trả về rồi, nhưng chưa có gì chạy

Bài viết của lab này: [kubectl apply trả về rồi, nhưng chưa có gì chạy](https://heyhieudvt.com/blog/kubectl-apply-tra-ve-roi-nhung-chua-co-gi-chay)

Bản ngắn cùng chủ đề: [kubectl apply chỉ lưu bản khai, controller mới tạo pod](https://heyhieudvt.com/blog/kubectl-apply-chi-luu-ban-khai-controller-moi-tao-pod)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-deployment-basics
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Lệnh trả về, việc chưa xong

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl get deployments,replicasets,pods
bash validation/check.sh 3
kubectl apply -f manifests/nginx-deployment.yaml
kubectl get deployments,pods -l app=nginx
kubectl rollout status deploy/nginx --timeout=120s
bash validation/check.sh 3
```

### 2. Ba pod không ai đặt tên

```bash
kubectl get pods -l app=nginx -o custom-columns=\
NAME:.metadata.name,HASH:.metadata.labels.pod-template-hash,\
OWNER:.metadata.ownerReferences[0].kind,OWNER-NAME:.metadata.ownerReferences[0].name
```

### 3. Object bạn không viết ra

```bash
kubectl get rs -l app=nginx
```

### 4. Xoá một pod, ReplicaSet tạo pod khác

```bash
pod=$(kubectl get pods -l app=nginx -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod "$pod"
kubectl get pods -l app=nginx --sort-by=.metadata.creationTimestamp
bash validation/check.sh 3
```

### 5. Xoá ReplicaSet, Deployment tạo lại

```bash
kubectl delete replicaset -l app=nginx
bash validation/check.sh 3
kubectl get rs,pods -l app=nginx
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/deployment-3-replicas.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
