# Reconciliation loop: vì sao pod bị xoá vẫn tự động khôi phục

Bài viết của lab này: [Reconciliation loop: vì sao pod bị xoá vẫn tự động khôi phục](https://heyhieudvt.com/blog/reconciliation-loop-vi-sao-pod-bi-xoa-van-tu-dong-khoi-phuc)

Bản ngắn cùng chủ đề: [Pod bị xoá không được khôi phục, controller tạo pod mới cho đủ số](https://heyhieudvt.com/blog/pod-bi-xoa-khong-duoc-khoi-phuc-controller-tao-pod-moi-cho-du-so)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-reconciliation-loop
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Trạng thái mong muốn

```bash
kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl get pods -l app=web
kubectl get pod,rs -l app=web -o custom-columns=\
NAME:.metadata.name,OWNER-KIND:.metadata.ownerReferences[0].kind,\
OWNER-NAME:.metadata.ownerReferences[0].name
bash validation/check.sh start
```

### 2. Xoá pod

```bash
kubectl delete pod -l app=web
bash validation/check.sh start
kubectl get pods -l app=web
```

### 3. Đổi số lượng mong muốn

```bash
kubectl scale deploy/web --replicas=5
bash validation/check.sh scaled
kubectl get rs -l app=web -o custom-columns=\
RS:.metadata.name,DESIRED:.spec.replicas,CURRENT:.status.replicas,READY:.status.readyReplicas
```

### 4. Đổi pod template

```bash
kubectl set env deployment/web DEMO=v2
kubectl rollout status deploy/web --timeout=120s
kubectl get rs -l app=web \
  -o custom-columns=RS:.metadata.name,DESIRED:.spec.replicas,CURRENT:.status.replicas
```

### 5. Controller tự kể lại

```bash
kubectl get events --field-selector reason=ScalingReplicaSet \
  -o custom-columns=REASON:.reason,MESSAGE:.message
bash validation/check.sh updated
```

### 6. Quay về template trước

```bash
kubectl rollout undo deployment/web
kubectl rollout status deployment/web --timeout=120s
bash validation/check.sh undone
kubectl get rs -l app=web \
  -o custom-columns=RS:.metadata.name,DESIRED:.spec.replicas,CURRENT:.status.replicas
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/reconciliation.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
