# Kubernetes · Cấp 1 · Bài 30 · Thực hành: Version của API, storage version và nâng cấp manifest cũ

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 30 · Thực hành: Version của API, storage version và nâng cấp manifest cũ](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-30-thuc-hanh-version-cua-api-storage-version-va-n)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 30: Version của API, storage version và nâng cấp manifest cũ](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-30-version-cua-api-storage-version-va-nang-cap-ma)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-api-deprecation
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm đang phục vụ những version nào của autoscaling

```bash
kubectl apply -f manifests/deployments.yaml
kubectl rollout status deployment/web --timeout=180s
kubectl rollout status deployment/api --timeout=180s

kubectl get deployments
kubectl api-versions | grep '^autoscaling/'
kubectl api-resources --api-group=autoscaling

bash validation/check.sh web
```

### 2. Đọc HPA web qua autoscaling/v2 và autoscaling/v1

```bash
kubectl apply -f manifests/hpa.yaml
bash validation/check.sh web
hpa=horizontalpodautoscalers.v2.autoscaling/web
kubectl get "$hpa" -o custom-columns='VERSION:.apiVersion'
q='{range .spec.metrics[*]}{.resource.name} {.resource.target}{"\n"}{end}'
kubectl get "$hpa" -o jsonpath="$q"

hpa=horizontalpodautoscalers.v1.autoscaling/web
kubectl get "$hpa" -o custom-columns='VERSION:.apiVersion,CPU:.spec.targetCPUUtilizationPercentage'
a='{.metadata.annotations.autoscaling\.alpha\.kubernetes\.io/metrics}'
kubectl get "$hpa" -o jsonpath="$a"; echo

```

### 3. etcd chỉ giữ một bản

```bash
kubectl apply -f manifests/hpa-v1.yaml
q='{range .spec.metrics[*]}{.resource.name} {.resource.target}{"\n"}{end}'
kubectl get horizontalpodautoscalers.v2.autoscaling/legacy -o jsonpath="$q"

kubectl wait -n kube-system --for=condition=Ready pod/etcd-lab-control-plane --timeout=60s
pki=/etc/kubernetes/pki/etcd
for n in web legacy; do
  printf '%s ' "$n"
  kubectl exec -n kube-system etcd-lab-control-plane -- etcdctl \
    --endpoints=https://127.0.0.1:2379 --cacert=$pki/ca.crt \
    --cert=$pki/healthcheck-client.crt --key=$pki/healthcheck-client.key \
    get "/registry/horizontalpodautoscalers/lab/$n" --print-value-only \
    | grep -a -o 'autoscaling/v[0-9a-z]*' | head -n 1
done

```

### 4. Apply manifest HPA cũ của api

```bash
kubectl apply -f manifests/api-hpa.yaml 2>&1
kubectl get --raw /apis/autoscaling/v2beta1 2>&1
bash validation/check.sh api
```

### 5. Sửa manifest HPA của api

```bash
sed 's#autoscaling/v2beta1#autoscaling/v2#' manifests/api-hpa.yaml | kubectl apply -f - 2>&1

kubectl explain hpa.spec.metrics.resource --api-version=autoscaling/v2 --recursive \
  | sed -n '/^FIELDS:/,$p'

diff manifests/api-hpa.yaml manifests/api-hpa-v2.yaml
kubectl apply -f manifests/api-hpa-v2.yaml
bash validation/check.sh api
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/api-hpa.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
