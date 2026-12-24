# kubectl logs --previous chỉ lùi một lần chạy vì kubelet xoá log cũ

Bài viết của lab này: [kubectl logs --previous chỉ lùi một lần chạy vì kubelet xoá log cũ](https://heyhieudvt.com/blog/kubectl-logs-previous-chi-lui-mot-lan-chay-vi-kubelet-xoa-log-cu)

Bản ngắn cùng chủ đề: [kubectl logs --previous chỉ lùi được một lần, log cũ bị kubelet xoá](https://heyhieudvt.com/blog/kubectl-logs-previous-chi-lui-duoc-mot-lan-log-cu-bi-kubelet-xoa)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-logs-previous
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Container chạy lại ba lần trong cùng một pod

```bash
kubectl apply -f manifests/api.yaml
for i in $(seq 240); do
  n=$(kubectl get pods -l app=api \
    -o jsonpath='{.items[0].status.containerStatuses[0].restartCount}')
  [ "$n" = 3 ] && break; sleep 1
done; [ "$n" = 3 ]

kubectl wait --for=condition=Ready pod -l app=api --timeout=60s
kubectl get pods -l app=api -o custom-columns=\
RESTARTS:.status.containerStatuses[0].restartCount,\
READY:.status.containerStatuses[0].ready,\
LAST_EXIT:.status.containerStatuses[0].lastState.terminated.exitCode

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
pod=$(kubectl get pods -l app=api -o jsonpath='{.items[0].metadata.name}')
node=$(kubectl get pod $pod -o jsonpath='{.spec.nodeName}')
dir=$(kubectl get pod $pod -o jsonpath='{.metadata.namespace}_{.metadata.name}_{.metadata.uid}')
kubectl get --raw "/api/v1/nodes/$node/proxy/logs/pods/$dir/app/" \
  | sed -n 's/.*>\(.*\)<\/a>/\1/p'

```

### 5. Một lần chạy cũng có trần dung lượng log

```bash
node=$(kubectl get pods -l app=api -o jsonpath='{.items[0].spec.nodeName}')
kubectl get --raw "/api/v1/nodes/$node/proxy/configz" \
  | grep -o '"containerLog[A-Za-z]*":[^,}]*'

```

### 6. Script tự kiểm với ba lần hỏng

```bash
bash validation/check.sh 3
```

### 7. Pod mới bắt đầu không có lần chạy trước

```bash
kubectl set env deploy/api MAX_FAIL=0
kubectl rollout status deploy/api --timeout=120s
for i in $(seq 60); do
  n=$(kubectl get pods -l app=api -o name | wc -l)
  [ "$n" = 1 ] && break; sleep 1
done; [ "$n" = 1 ]

kubectl logs deploy/api; kubectl logs deploy/api --previous
bash validation/check.sh 0
```

### 8. Tự làm: app hỏng hai lần

```bash
bash validation/check.sh 2
kubectl set env deploy/api MAX_FAIL=2
kubectl rollout status deploy/api --timeout=180s
bash validation/check.sh 2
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
