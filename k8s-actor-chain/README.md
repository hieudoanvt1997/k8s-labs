# Thành phần nào làm việc gì: khi hỏng thì đọc log ở đâu

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml
cd k8s-actor-chain
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Chuỗi có tên

```bash
kubectl apply -f manifests/web.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get events --sort-by=.metadata.creationTimestamp -o custom-columns=SOURCE:.source.component,OBJECT:.involvedObject.name,REASON:.reason
```

### 2. Hai pod, hai tầng hỏng

```bash
kubectl apply -f manifests/image-pull-fails.yaml
kubectl apply -f manifests/unschedulable.yaml
kubectl wait --for=jsonpath='{.status.containerStatuses[0].state.waiting.reason}'=ImagePullBackOff pod -l app=pull-fail --timeout=120s
kubectl get pods
```

### 3. Đọc log của thành phần nào

```bash
kubectl get pods -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName,PHASE:.status.phase
kubectl get events --field-selector type!=Normal --sort-by=.metadata.creationTimestamp -o custom-columns=SOURCE:.source.component,OBJECT:.involvedObject.name,REASON:.reason
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/actor-chain.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
