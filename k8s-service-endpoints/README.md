# Pod bị thay thì IP đổi theo: vì sao Service vẫn trỏ đúng

Bài viết của lab này: [Pod bị thay thì IP đổi theo: vì sao Service vẫn trỏ đúng](https://heyhieudvt.com/blog/pod-doi-ip-lien-tuc-vi-sao-service-van-tro-dung)

Bản ngắn cùng chủ đề: [Service không giữ IP của pod: danh sách nằm ở EndpointSlice](https://heyhieudvt.com/blog/service-khong-giu-ip-cua-pod-danh-sach-nam-o-endpointslice)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-service-endpoints
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod, Service và EndpointSlice

```bash
kubectl apply -f manifests/web.yaml -f manifests/web-service.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
kubectl get pods -l app=web \
  -o custom-columns=POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName

kubectl get svc web -o wide
kubectl get endpointslices -l kubernetes.io/service-name=web -o custom-columns=\
SLICE:.metadata.name,ENDPOINTS:.endpoints[*].addresses,READY:.endpoints[*].conditions.ready

```

### 2. Pod đổi, danh sách theo kịp

```bash
bash validation/check.sh synced
kubectl delete pod -l app=web
kubectl wait --for=jsonpath='{.status.readyReplicas}'=3 deploy/web --timeout=120s
for i in $(seq 5); do bash validation/check.sh synced >/dev/null && exit 0; sleep 2; done; exit 1
kubectl get pods -l app=web \
  -o custom-columns=POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName

kubectl get endpointslices -l kubernetes.io/service-name=web -o custom-columns=\
SLICE:.metadata.name,ENDPOINTS:.endpoints[*].addresses,READY:.endpoints[*].conditions.ready

kubectl get svc web -o wide
bash validation/check.sh synced
```

### 3. Có địa chỉ, không có đích

```bash
kubectl apply -f manifests/web-typo.yaml
kubectl get svc -o wide
kubectl get endpointslices -o custom-columns=\
'SLICE:.metadata.name,SERVICE:.metadata.labels.kubernetes\.io/service-name,'\
'ENDPOINTS:.endpoints[*].addresses'

bash validation/check.sh typo
```

### 4. Sửa selector, danh sách có pod

```bash
kubectl set selector service web-typo app=web
bash validation/check.sh typo
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/service-endpoints.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
