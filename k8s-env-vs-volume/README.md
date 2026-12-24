# Vì sao sửa ConfigMap chỉ cập nhật volume mà bỏ qua env và subPath?

Bài viết của lab này: [Vì sao sửa ConfigMap chỉ cập nhật volume mà bỏ qua env và subPath?](https://heyhieudvt.com/blog/vi-sao-sua-configmap-chi-cap-nhat-volume-ma-bo-qua-env-va-subpath)

Bản ngắn cùng chủ đề: [Vì sao sửa ConfigMap thì volume đổi còn biến môi trường thì không?](https://heyhieudvt.com/blog/vi-sao-sua-configmap-thi-volume-doi-con-bien-moi-truong-thi-khong)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-env-vs-volume
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Một key ConfigMap, ba cách nạp

```bash
kubectl apply -f manifests/app-config-v1.yaml
kubectl apply -f manifests/app.yaml
kubectl wait --for=condition=Ready pod/app --timeout=120s
kubectl exec app -- sh -c 'echo "env:     $GREETING"
  echo "volume:  $(cat /config/greeting)"
  echo "subPath: $(cat /etc/app/greeting)"'

bash validation/check.sh v1
```

### 2. Sửa ConfigMap chỉ đổi file trong volume

```bash
kubectl apply -f manifests/app-config-v2.yaml
kubectl exec app -- sh -c 'for i in $(seq 180); do
  grep -q v2 /config/greeting && exit 0; sleep 1; done; exit 1'

kubectl exec app -- sh -c 'echo "env:     $GREETING"
  echo "volume:  $(cat /config/greeting)"
  echo "subPath: $(cat /etc/app/greeting)"'

bash validation/check.sh v2
```

### 3. Biến môi trường nằm trong process, không nằm trong file

```bash
kubectl exec app -- cat /proc/1/environ | tr '\0' '\n' | grep '^GREETING='
```

### 4. File subPath là file cũ đã bị xoá khỏi volume

```bash
kubectl exec app -- stat -L -c '%n: links=%h' /config/greeting /etc/app/greeting
```

### 5. Bảng mount ghi file subPath là file đã xoá

```bash
kubectl exec app -- grep -E ' /(config|etc/app/greeting) ' /proc/self/mountinfo |
  awk '{print $5, $4}' |
  sed -E -e 's#^([^ ]+) [^ ]*/pods/[0-9a-f-]+/#\1 <POD_DIR>/#' \
    -e 's/[.][.][0-9]{4}(_[0-9]{2}){5}[.][0-9]+/..<TIMESTAMP>/g' |
  sort

```

### 6. Container khởi động lại trong cùng pod

```bash
kubectl exec app -- touch /tmp/stop
kubectl wait pod/app --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1

kubectl wait --for=condition=Ready pod/app --timeout=120s
kubectl get pod app -o custom-columns=POD:.metadata.name,\
RESTARTS:.status.containerStatuses[0].restartCount,\
LAST_EXIT:.status.containerStatuses[0].lastState.terminated.exitCode,\
LAST_REASON:.status.containerStatuses[0].lastState.terminated.reason

```

### 7. Container mới nhận giá trị mới

```bash
kubectl exec app -- sh -c 'echo "env:     $GREETING"
  echo "volume:  $(cat /config/greeting)"
  echo "subPath: $(cat /etc/app/greeting)"'

```

### 8. subPath được gắn lại vào file hiện tại

```bash
kubectl exec app -- grep -E ' /(config|etc/app/greeting) ' /proc/self/mountinfo |
  awk '{print $5, $4}' |
  sed -E -e 's#^([^ ]+) [^ ]*/pods/[0-9a-f-]+/#\1 <POD_DIR>/#' \
    -e 's/[.][.][0-9]{4}(_[0-9]{2}){5}[.][0-9]+/..<TIMESTAMP>/g' |
  sort

bash validation/check.sh v2
```

### 9. Tự làm: đưa cả ba cách lên v3

```bash
kubectl apply -f manifests/app-config-v3.yaml
kubectl exec app -- sh -c 'for i in $(seq 180); do
  grep -q v3 /config/greeting && exit 0; sleep 1; done; exit 1'

bash validation/check.sh v3
kubectl exec app -- touch /tmp/stop
kubectl wait pod/app --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=2

kubectl wait --for=condition=Ready pod/app --timeout=120s
bash validation/check.sh v3
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/env-vs-volume.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
