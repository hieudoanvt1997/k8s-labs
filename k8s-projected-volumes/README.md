# Kubernetes · Cấp 1 · Bài 25 · Thực hành: emptyDir, downwardAPI và projected volume của pod

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 25 · Thực hành: emptyDir, downwardAPI và projected volume của pod](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-25-thuc-hanh-emptydir-downwardapi-va-projected-vo)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 25: emptyDir, downwardAPI và projected volume của pod](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-25-emptydir-downwardapi-va-projected-volume-cua-p)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-projected-volumes
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod web có những volume nào

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml -f manifests/api.yaml
kubectl wait pod/web pod/api --for=condition=Ready --timeout=180s

cols='NAME:.metadata.name,STATUS:.status.phase,NODE:.spec.nodeName'
kubectl get pods -o custom-columns="$cols,TRACK:.metadata.labels.track"

kubectl describe pod web | sed -n '/^Volumes:/,/^QoS Class:/p' | grep -v '^QoS Class:'

kubectl exec web -- ls /cache /etc/podinfo /var/run/secrets/kubernetes.io/serviceaccount
kubectl exec web -- grep -H . /etc/podinfo/labels

kubectl exec web -- sh -c '
  for d in /cache /etc/podinfo /var/run/secrets/kubernetes.io/serviceaccount; do
    touch "$d/probe" 2>&1 && echo "wrote $d/probe"
  done; true'

prog='$2 ~ /cache|podinfo|serviceaccount/ {print $2, $3, substr($4, 1, 2)}'
kubectl exec web -- awk "$prog" /proc/mounts

bash validation/check.sh web canary
```

### 2. Đổi label track của web

```bash
kubectl label pod web track=canary --overwrite
timeout 120 sh -c 'until kubectl exec web -- grep -q canary /etc/podinfo/labels; do sleep 1; done'
kubectl exec web -- grep -H . /etc/podinfo/labels
kubectl exec web -- sh -c 'echo "TRACK=$TRACK"'

bash validation/check.sh web canary
```

### 3. Thư mục của pod trên node

```bash
uid=$(kubectl get pod web -o jsonpath='{.metadata.uid}')
docker exec lab-worker sh -c "ls -d /var/lib/kubelet/pods/$uid/volumes/*/*" | sed "s|$uid|<uid>|"
docker exec lab-worker grep "$uid" /proc/mounts | awk '{print $3, $2}' | sed "s|$uid|<uid>|"
docker exec lab-worker ls "/var/lib/kubelet/pods/$uid/volumes/kubernetes.io~empty-dir/cache"

```

### 4. Token của web trước và sau khi xoá pod

```bash
kubectl exec web -- cat /var/run/secrets/kubernetes.io/serviceaccount/token > /tmp/web-token
kubectl exec web -- cat /var/run/secrets/kubernetes.io/serviceaccount/ca.crt > /tmp/web-ca.crt
server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
token=$(cat /tmp/web-token)
kubectl --kubeconfig=/dev/null --server="$server" --certificate-authority=/tmp/web-ca.crt \
  --token="$token" auth whoami | grep -E 'Username|node-name|pod-'
kubectl get pod web -o jsonpath='{.metadata.uid}{"\n"}' | tee /tmp/web-uid

kubectl delete pod web
uid=$(cat /tmp/web-uid)
timeout 60 sh -c "until ! docker exec lab-worker test -e /var/lib/kubelet/pods/$uid; do
  sleep 1; done"
sleep 10

server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
token=$(cat /tmp/web-token)
kubectl --kubeconfig=/dev/null --server="$server" --certificate-authority=/tmp/web-ca.crt \
  --token="$token" auth whoami 2>&1

uid=$(cat /tmp/web-uid)
docker exec lab-worker ls "/var/lib/kubelet/pods/$uid" 2>&1 | sed "s|$uid|<uid>|"

token=$(cat /tmp/web-token)
review='{"apiVersion":"authentication.k8s.io/v1","kind":"TokenReview","spec":{"token":"%s"}}'
printf "$review" "$token" | kubectl create -f - -o jsonpath='{.status.error}{"\n"}'

server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
token=$(kubectl create token default --duration=10m)
kubectl --kubeconfig=/dev/null --server="$server" --certificate-authority=/tmp/web-ca.crt \
  --token="$token" auth whoami

```

### 5. Cho api đọc được label mới

```bash
bash validation/check.sh api canary
diff manifests/api.yaml manifests/api-v2.yaml
kubectl apply -f manifests/api-v2.yaml 2>&1 | head -n 1 | cut -d'`' -f1
kubectl delete pod api
kubectl apply -f manifests/api-v2.yaml
kubectl wait pod/api --for=condition=Ready --timeout=120s

bash validation/check.sh api canary
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/podinfo.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
