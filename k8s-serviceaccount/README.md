# Kubernetes · Cấp 1 · Bài 33 · Thực hành: ServiceAccount và token của pod khi gọi API server

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 33 · Thực hành: ServiceAccount và token của pod khi gọi API server](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-33-thuc-hanh-serviceaccount-va-token-cua-pod-khi)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 33: ServiceAccount và token của pod khi gọi API server](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-33-serviceaccount-va-token-cua-pod-khi-goi-api-se)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- jq.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-serviceaccount
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod web gọi API server bằng ai

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/api-client.yaml -f manifests/flags.yaml
kubectl apply -f manifests/web.yaml -f manifests/report.yaml -f manifests/rotate.yaml
kubectl rollout status deployment/web deployment/report --timeout=180s
kubectl wait pod/rotate --for=condition=Ready --timeout=180s

kubectl get serviceaccounts
cols='NAME:.metadata.name,SERVICEACCOUNT:.spec.serviceAccountName,STATUS:.status.phase'
kubectl get pods -l app=web -o custom-columns="$cols"

kubectl exec deploy/web -- sh /client/get-flags.sh | jq -r '.message // (.data | tojson)'

bash validation/check.sh web flags-reader
```

### 2. Cấp quyền cho flags-reader rồi chuyển web sang

```bash
kubectl apply -f manifests/flags-reader.yaml
user=system:serviceaccount:lab:flags-reader
timeout 30 bash -c "until kubectl auth can-i get configmaps/flags --as=$user >/dev/null; do
  sleep 1; done"
kubectl auth can-i get configmaps/flags --as="$user"

kubectl exec deploy/web -- sh /client/get-flags.sh | jq -r '.message // (.data | tojson)'

bash validation/check.sh web flags-reader
pod=$(kubectl get pod -l app=web -o name)
kubectl patch "$pod" -p '{"spec":{"serviceAccountName":"flags-reader"}}' 2>&1 \
  | head -n 1 | cut -d'`' -f1

old=$(kubectl get pod -l app=web -o name)
kubectl set serviceaccount deployment web flags-reader
kubectl rollout status deployment/web --timeout=120s | tail -n 1
kubectl wait --for=delete "$old" --timeout=60s >/dev/null
kubectl get "$old" 2>&1

cols='NAME:.metadata.name,SERVICEACCOUNT:.spec.serviceAccountName,STATUS:.status.phase'
kubectl get pods -l app=web -o custom-columns="$cols"

kubectl exec deploy/web -- sh /client/get-flags.sh | jq -r '.message // (.data | tojson)'

bash validation/check.sh web flags-reader
```

### 3. Tên và thời hạn nằm trong token

```bash
bash validation/token-claims.sh deploy/web /var/run/secrets/kubernetes.io/serviceaccount/token

```

### 4. Kubelet thay token của pod rotate

```bash
bash validation/token-claims.sh rotate /var/run/secrets/tokens/token
bash validation/wait-new-token.sh rotate /var/run/secrets/tokens/token
bash validation/token-claims.sh rotate /var/run/secrets/tokens/token
```

### 5. Cho report liệt kê được pod

```bash
bash validation/check.sh report report
diff manifests/report.yaml manifests/report-v2.yaml
kubectl apply -f manifests/report-rbac.yaml
kubectl apply -f manifests/report-v2.yaml
kubectl rollout status deployment/report --timeout=120s | tail -n 1

bash validation/check.sh report report
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/serviceaccount.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
