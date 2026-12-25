# Kubernetes · Cấp 0 · Bài 5 · Thực hành: Thao tác với pod bằng kubectl logs, exec và delete

Bài viết của lab này: [Kubernetes · Cấp 0 · Bài 5 · Thực hành: Thao tác với pod bằng kubectl logs, exec và delete](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-5-thuc-hanh-thao-tac-voi-pod-bang-kubectl-logs-ex)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 0 · Bài 5: Thao tác với pod bằng kubectl logs, exec và delete](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-5-thao-tac-voi-pod-bang-kubectl-logs-exec-va-dele)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-first-pod
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Tạo pod web

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl get nodes
kubectl get pods

bash validation/check.sh running
kubectl get pods --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=120s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

kubectl get pod web -o wide
bash validation/check.sh running
```

### 2. exec và logs

```bash
kubectl exec web -- cat /etc/hostname
kubectl exec web -- curl -s -o /dev/null -w '%{http_code}\n' http://localhost/

kubectl logs web --tail=2
docker exec lab-worker sh -c 'ls -d /var/log/pods/lab_*'
docker exec lab-worker sh -c 'tail -n 2 /var/log/pods/lab_web_*/web/0.log'

```

### 3. Container dừng thì được chạy lại

```bash
kubectl exec web -- nginx -s quit 2>&1
kubectl wait pod/web --timeout=120s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1
kubectl wait pod/web --for=condition=Ready --timeout=60s
kubectl get pod web -o wide

kubectl logs web --previous | grep -E 'GET /|SIGQUIT'
docker exec lab-worker sh -c 'ls /var/log/pods/lab_web_*/web/'
bash validation/check.sh restarted
```

### 4. Xoá pod thì mất hẳn

```bash
cols='NAMESPACE:.metadata.namespace,NAME:.metadata.name,OWNER:.metadata.ownerReferences[*].kind'
kubectl get pods -A -o custom-columns="$cols" | grep -E '^NAMESPACE|coredns|web'

kubectl get pods --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl delete pod web
sleep 1; kill $!; cat /tmp/w.txt

kubectl get pods
kubectl logs web

bash validation/check.sh running
```

### 5. Thư mục log đi theo pod

```bash
timeout 120 sh -c \
  'until ! docker exec lab-worker ls /var/log/pods | grep -q lab_web; do sleep 2; done'
docker exec lab-worker ls /var/log/pods

```

### 6. Tạo lại pod web

```bash
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=120s
for i in 1 2 3; do kubectl exec web -- curl -s -o /dev/null http://localhost/; done
kubectl logs web | grep -c '"GET / HTTP/1.1" 200'
docker exec lab-worker sh -c 'ls -d /var/log/pods/lab_*'

bash validation/check.sh served
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/first-pod.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
