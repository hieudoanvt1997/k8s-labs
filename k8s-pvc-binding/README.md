# Pod Pending vì PVC: lỗi StorageClass chỉ hiện trong event của PVC

Bài viết của lab này: [Pod Pending vì PVC: lỗi StorageClass chỉ hiện trong event của PVC](https://heyhieudvt.com/blog/pod-pending-vi-pvc-loi-storageclass-chi-hien-trong-event-cua-pvc)

Bản ngắn cùng chủ đề: [Pod Pending vì PVC chưa bind: lý do nằm ở event của PVC](https://heyhieudvt.com/blog/pod-pending-vi-pvc-chua-bind-ly-do-nam-o-event-cua-pvc)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-pvc-binding
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Pod và PVC cùng Pending

```bash
kubectl apply -f manifests/data-pvc.yaml -f manifests/web.yaml
kubectl wait --for=condition=PodScheduled=false pod -l app=web --timeout=60s
kubectl get pods -o wide
kubectl get pvc -o custom-columns-file=validation/pvc-columns.txt
bash validation/check.sh running
```

### 2. PVC probe Pending vì chờ pod đầu tiên

```bash
kubectl apply -f manifests/probe-pvc.yaml
for i in $(seq 30); do bash validation/events.sh pvc/probe | grep -q WaitForFirstConsumer && exit 0; sleep 1; done; exit 1
kubectl get pvc -o custom-columns-file=validation/pvc-columns.txt
kubectl get storageclass
bash validation/events.sh pvc/probe
```

### 3. Lý do nằm trên PVC

```bash
bash validation/events.sh $(kubectl get pod -l app=web -o name)
bash validation/events.sh pvc/data
```

### 4. Tạo lại PVC, theo dõi tới Bound

```bash
kubectl patch pvc data -p '{"spec":{"storageClassName":"standard"}}' 2>&1 \
  | grep -E 'invalid|StorageClassName'

kubectl delete pvc data
kubectl get pvc -l app=web --watch-only \
  -o custom-columns-file=validation/pvc-columns.txt > /tmp/pvc-watch.txt &
sleep 2; kubectl apply -f manifests/data-pvc-fixed.yaml
kubectl wait pvc/data --for=jsonpath='{.status.phase}'=Bound --timeout=120s >/dev/null
sleep 1; kill $!; cat /tmp/pvc-watch.txt

kubectl rollout status deployment/web --timeout=120s
kubectl get pods -o wide
bash validation/check.sh running
```

### 5. managedFields và event của PVC mới

```bash
bash validation/who-wrote.sh pvc/data
bash validation/events.sh pvc/data
kubectl get pv -o custom-columns-file=validation/pv-columns.txt
kubectl get pod -l app=web -o custom-columns=POD:.metadata.name,NODE:.spec.nodeName

```

### 6. Tự làm: Deployment trỏ tới PVC không tồn tại

```bash
kubectl apply -f manifests/report.yaml
kubectl wait --for=condition=PodScheduled=false pod -l app=report --timeout=60s
bash validation/check.sh report
bash validation/events.sh $(kubectl get pod -l app=report -o name)
sed 's/claimName: report-dat$/claimName: report-data/' manifests/report.yaml \
  | kubectl apply -f -

kubectl rollout status deployment/report --timeout=120s
bash validation/check.sh report
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/pvc-binding.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
