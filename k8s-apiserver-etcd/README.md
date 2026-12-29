# Kubernetes · Cấp 2 · Bài 1 · Thực hành: Lưu object vào etcd, resourceVersion và lỗi Conflict

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 1 · Thực hành: Lưu object vào etcd, resourceVersion và lỗi Conflict](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-1-thuc-hanh-luu-object-vao-etcd-resourceversion-v)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 1: Lưu object vào etcd, resourceVersion và lỗi Conflict](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-1-luu-object-vao-etcd-resourceversion-va-loi-conf)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-apiserver-etcd
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Các object của namespace lab nằm ở key nào

```bash
kubectl apply -f manifests/app-config.yaml
kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=180s
kubectl wait -n kube-system --for=condition=Ready pod/etcd-lab-control-plane --timeout=60s

kubectl get deployments,services,configmaps
bash validation/etcdctl.sh get /registry/ --prefix --keys-only \
  | grep -E '/lab(/|$)|/minions/' | grep -v '^/registry/events/'

bash validation/check.sh
```

### 2. resourceVersion trước và sau một lần sửa

```bash
cols=NAME:.metadata.name,RESOURCEVERSION:.metadata.resourceVersion
kubectl get configmap app -o custom-columns="$cols,COLOR:.data.color,SIZE:.data.size"
bash validation/etcdctl.sh get /registry/configmaps/lab/app --keys-only -w fields \
  | grep -E '"(Revision|Key|CreateRevision|ModRevision|Version)"'

kubectl get configmap app -o yaml > /tmp/app.yaml
rv=$(kubectl get lease -n kube-node-lease lab-worker -o jsonpath='{.metadata.resourceVersion}')
timeout 60 sh -c "until kubectl get lease -n kube-node-lease lab-worker \
  -o jsonpath='{.metadata.resourceVersion}' | grep -qvx $rv; do sleep 1; done"

kubectl patch configmap app --type merge -p '{"data":{"color":"blue"}}'

cols=NAME:.metadata.name,RESOURCEVERSION:.metadata.resourceVersion
kubectl get configmap app -o custom-columns="$cols,COLOR:.data.color,SIZE:.data.size"
bash validation/etcdctl.sh get /registry/configmaps/lab/app --keys-only -w fields \
  | grep -E '"(Revision|Key|CreateRevision|ModRevision|Version)"'
kubectl get leases -n kube-node-lease -o custom-columns="$cols"

```

### 3. Ghi bản đã lưu lên cụm

```bash
sed 's/size: small/size: large/' /tmp/app.yaml > /tmp/app-large.yaml
grep -E '^  (color|size):|resourceVersion:' /tmp/app-large.yaml

kubectl replace -f - < /tmp/app-large.yaml 2>&1
bash validation/check.sh
```

### 4. resourceVersion không nằm trong value

```bash
uid=$(kubectl get configmap app -o jsonpath='{.metadata.uid}')
rv=$(kubectl get configmap app -o jsonpath='{.metadata.resourceVersion}')
bash validation/etcdctl.sh get /registry/configmaps/lab/app --print-value-only > /tmp/value
head -c 4 /tmp/value | od -An -c
n_uid=$(grep -a -c "$uid" /tmp/value)
n_rv=$(grep -a -c "$rv" /tmp/value)
echo "lines with uid $uid: $n_uid"
echo "lines with resourceVersion $rv: $n_rv"

q='color={.data.color} size={.data.size}{"\n"}'
printf 'dry run  '
sed '/resourceVersion:/d' /tmp/app-large.yaml \
  | kubectl replace --dry-run=server -f - -o jsonpath="$q" 2>&1
printf 'stored   '
kubectl get configmap app -o jsonpath="$q"

```

### 5. Ghi size large mà giữ color của đồng nghiệp

```bash
kubectl get configmap app -o yaml > /tmp/app.yaml
sed 's/size: small/size: large/' /tmp/app.yaml > /tmp/app-large.yaml
kubectl replace -f - < /tmp/app-large.yaml

bash validation/check.sh
cols=NAME:.metadata.name,RESOURCEVERSION:.metadata.resourceVersion
kubectl get configmap app -o custom-columns="$cols,COLOR:.data.color,SIZE:.data.size"
bash validation/etcdctl.sh get /registry/configmaps/lab/app --keys-only -w fields \
  | grep -E '"(Revision|Key|CreateRevision|ModRevision|Version)"'

```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/app-config.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
