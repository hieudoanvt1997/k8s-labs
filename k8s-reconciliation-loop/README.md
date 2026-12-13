# Reconciliation loop: vì sao pod bị xoá vẫn tự động khôi phục

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.29.15, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

> Bài này chạy lần đầu trên Kubernetes 1.29.15; kind không có node image cho bản đó. Dùng cấu hình mặc định bên dưới, output có thể khác ở chi tiết nhỏ.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/default.yaml
cd k8s-reconciliation-loop
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Trạng thái mong muốn

```bash
kubectl apply -f manifests/web.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get pods -l app=web
```

### 2. Xoá pod

```bash
kubectl delete pod -l app=web
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get pods -l app=web
```

### 3. Deployment → ReplicaSet → pod

```bash
kubectl get deploy,rs,pod -l app=web
kubectl get pod,rs -l app=web -o custom-columns=NAME:.metadata.name,OWNER-KIND:.metadata.ownerReferences[0].kind,OWNER-NAME:.metadata.ownerReferences[0].name
```

### 4. Đổi số lượng mong muốn

```bash
kubectl scale deploy/web --replicas=5
kubectl wait --for=jsonpath='{.status.readyReplicas}'=5 deploy/web --timeout=120s
kubectl get rs -l app=web -o custom-columns=RS:.metadata.name,DESIRED:.spec.replicas,CURRENT:.status.replicas,READY:.status.readyReplicas,OBSERVED-GEN:.status.observedGeneration
```

### 5. Đổi pod template

```bash
kubectl set env deployment/web DEMO=v2
kubectl rollout status deploy/web --timeout=120s
kubectl get rs -l app=web -o custom-columns=RS:.metadata.name,DESIRED:.spec.replicas,CURRENT:.status.replicas
```

### 6. Controller tự kể lại

```bash
kubectl get events --field-selector reason=ScalingReplicaSet -o custom-columns=REASON:.reason,MESSAGE:.message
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
