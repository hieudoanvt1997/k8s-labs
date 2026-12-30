# Kubernetes · Cấp 2 · Bài 5 · Thực hành: Role, ClusterRole và phạm vi của binding

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 5 · Thực hành: Role, ClusterRole và phạm vi của binding](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-5-thuc-hanh-role-clusterrole-va-pham-vi-cua-bindi)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 5: Role, ClusterRole và phạm vi của binding](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-5-role-clusterrole-va-pham-vi-cua-binding)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-clusterrole-binding
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Quyền của oncall đang nằm ở đâu

```bash
kubectl apply -f manifests/pods.yaml
kubectl wait --for=condition=Ready pod/web --timeout=120s
kubectl wait -n team-b --for=condition=Ready pod/api --timeout=120s

kubectl apply -f manifests/oncall-role.yaml

kubectl get rolebinding -o wide
kubectl describe role oncall-read

bash validation/check.sh oncall
```

### 2. Gửi request nhân danh oncall

```bash
kubectl get pods --as=oncall 2>&1
kubectl get nodes --as=oncall 2>&1
kubectl get pods -n team-b --as=oncall 2>&1
kubectl get pods -A --as=oncall 2>&1

```

### 3. Hỏi trước bằng kubectl auth can-i

```bash
kubectl auth can-i list nodes --as=oncall 2>&1
kubectl auth can-i list nodes -A --as=oncall

kubectl auth can-i --list --as=oncall | grep -E '^(Resources|pods|nodes) '

bash validation/can-i.sh oncall
```

### 4. Vì sao Role không với tới node

```bash
kubectl api-resources | grep -E '^(NAME|nodes|pods|roles|clusterroles) '

bash validation/sar.sh oncall list nodes lab
bash validation/sar.sh oncall list nodes

```

### 5. Cấp quyền cấp cụm cho oncall

```bash
kubectl apply -f manifests/oncall-cluster.yaml
kubectl delete -f manifests/oncall-role.yaml

timeout 30 sh -c 'until kubectl auth can-i list nodes -A --as=oncall >/dev/null 2>&1; do sleep 1; done'

bash validation/can-i.sh oncall
bash validation/sar.sh oncall list nodes
bash validation/check.sh oncall
```

### 6. Dùng lại ClusterRole edit trong namespace lab

```bash
bash validation/can-i.sh dev
kubectl apply -f manifests/dev-edit.yaml

timeout 30 sh -c 'until kubectl auth can-i delete pods -n lab --as=dev >/dev/null 2>&1; do sleep 1; done'

bash validation/can-i.sh dev
bash validation/sar.sh dev delete pods lab
bash validation/sar.sh dev delete pods team-b

bash validation/check.sh dev
```

### 7. Cho dev đọc pod ở team-b

```bash
bash validation/check.sh team-b
sed -e 's/dev-edit/dev-view/' -e 's/name: edit/name: view/' manifests/dev-edit.yaml \
  | kubectl apply -n team-b -f -

timeout 30 sh -c 'until kubectl auth can-i list pods -n team-b --as=dev >/dev/null 2>&1; do sleep 1; done'

bash validation/can-i.sh dev
bash validation/check.sh team-b
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/rbac-scope.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
