# Secret chỉ là base64: ba cửa đọc giá trị ở API, etcd và trong pod

Bài viết của lab này: [Secret chỉ là base64: ba cửa đọc giá trị ở API, etcd và trong pod](https://heyhieudvt.com/blog/secret-chi-la-base64-ba-cua-doc-gia-tri-o-api-etcd-va-trong-pod)

Bản ngắn cùng chủ đề: [Ba chỗ đọc được Secret: API base64, etcd và quyền tạo pod](https://heyhieudvt.com/blog/ba-cho-doc-duoc-secret-api-base64-etcd-va-quyen-tao-pod)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-secret-base64
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Base64 giải ngược không cần khoá

```bash
kubectl create secret generic db-pass --from-literal=password=s3cr3t-db
kubectl wait -n kube-system --for=condition=Ready pod/etcd-lab-control-plane --timeout=120s
kubectl get secret db-pass -o jsonpath='{.data.password}'; echo
kubectl get secret db-pass -o jsonpath='{.data.password}' | base64 -d; echo
echo -n s3cr3t-db | base64

```

### 2. etcd giữ byte gốc khi chưa bật encryption at rest

```bash
kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt \
  --key=/etc/kubernetes/pki/etcd/healthcheck-client.key \
  get /registry/secrets/ --prefix --keys-only | grep db-pass

NS=$(kubectl config view --minify -o jsonpath='{..namespace}')
kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt \
  --key=/etc/kubernetes/pki/etcd/healthcheck-client.key \
  get "/registry/secrets/$NS/db-pass" --print-value-only \
  | tr -c '[:print:]' '.' | grep -a -o -E -e '^k8s' -e 'password.{11}'

```

### 3. kube-apiserver không có cấu hình encryption

```bash
kubectl get pod -n kube-system kube-apiserver-lab-control-plane \
  -o jsonpath='{.spec.containers[0].command}' | tr ',' '\n' | grep -E 'etcd-|encryption'

```

### 4. Quyền tạo pod mở đường đọc Secret

```bash
kubectl apply -f manifests/role-pod-creator.yaml
timeout 30 sh -c 'until kubectl auth can-i create pods --as=dev >/dev/null; do sleep 1; done'
kubectl get secret db-pass --as=dev
bash validation/check.sh pod
kubectl apply -f manifests/secret-reader.yaml --as=dev
kubectl wait --for=condition=Ready pod/secret-reader --timeout=120s
kubectl logs secret-reader --as=dev
bash validation/check.sh pod
```

### 5. Volume Secret nằm trên tmpfs

```bash
kubectl exec secret-reader -- mount | grep /etc/db | cut -d' ' -f1-5
```

### 6. Quyền tạo Deployment cũng mở đường đọc Secret

```bash
bash validation/check.sh deployment
kubectl apply -f manifests/role-deployer.yaml
timeout 30 sh -c 'until kubectl auth can-i create deployments.apps --as=deployer \
  >/dev/null; do sleep 1; done'

kubectl apply -f manifests/deploy-reader.yaml --as=deployer
kubectl wait --for=condition=Available deploy/deploy-reader --timeout=120s
kubectl logs deploy/deploy-reader --as=deployer
bash validation/check.sh deployment
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/secret-base64.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
