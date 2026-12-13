# kubectl logs --previous chỉ lùi một lần chạy vì kubelet xoá log cũ

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml
cd k8s-logs-previous
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Container chạy lại ba lần trong cùng một pod

```bash
kubectl apply -f manifests/api.yaml
for i in $(seq 240); do [ "$(kubectl get pods -l app=api -o jsonpath='{.items[0].status.containerStatuses[0].restartCount}')" = 3 ] && exit 0; sleep 1; done; exit 1
kubectl wait --for=condition=Ready pod -l app=api --timeout=60s
kubectl get pods -l app=api -o custom-columns=RESTARTS:.status.containerStatuses[0].restartCount,READY:.status.containerStatuses[0].ready,LAST_EXIT:.status.containerStatuses[0].lastState.terminated.exitCode
```

### 2. kubectl logs đọc lần chạy đang chạy

```bash
kubectl logs deploy/api
```

### 3. --previous lùi đúng một lần chạy

```bash
kubectl logs deploy/api --previous
```

### 4. kubelet xoá file log của các lần chạy cũ

```bash
for i in $(seq 150); do [ "$(kubectl get --raw "/api/v1/nodes/$(kubectl get pods -l app=api -o jsonpath='{.items[0].spec.nodeName}')/proxy/logs/pods/$(kubectl get pods -l app=api -o jsonpath='{.items[0].metadata.namespace}_{.items[0].metadata.name}_{.items[0].metadata.uid}')/app/" | grep -c '\.log</a>')" = 2 ] && exit 0; sleep 1; done; exit 1
kubectl get --raw "/api/v1/nodes/$(kubectl get pods -l app=api -o jsonpath='{.items[0].spec.nodeName}')/proxy/logs/pods/$(kubectl get pods -l app=api -o jsonpath='{.items[0].metadata.namespace}_{.items[0].metadata.name}_{.items[0].metadata.uid}')/app/" | sed -n 's/.*>\(.*\)<\/a>/\1/p'
```

### 5. Một lần chạy cũng có trần dung lượng log

```bash
kubectl get --raw "/api/v1/nodes/$(kubectl get pods -l app=api -o jsonpath='{.items[0].spec.nodeName}')/proxy/configz" | grep -o '"containerLog[A-Za-z]*":[^,}]*'
```

### 6. Pod mới bắt đầu không có lần chạy trước

```bash
kubectl set env deploy/api MAX_FAIL=0
kubectl rollout status deploy/api --timeout=120s
for i in $(seq 60); do [ "$(kubectl get pods -l app=api -o name | wc -l)" = 1 ] && exit 0; sleep 1; done; exit 1
kubectl logs deploy/api; kubectl logs deploy/api --previous
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/logs-previous.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
