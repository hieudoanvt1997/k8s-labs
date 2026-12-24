# emptyDir, PVC và filesystem container: dữ liệu mất khi nào?

Bài viết của lab này: [emptyDir, PVC và filesystem container: dữ liệu mất khi nào?](https://heyhieudvt.com/blog/emptydir-pvc-va-filesystem-container-du-lieu-mat-khi-nao)

Bản ngắn cùng chủ đề: [Filesystem container, emptyDir và PVC: file của pod mất khi nào?](https://heyhieudvt.com/blog/filesystem-container-emptydir-va-pvc-file-cua-pod-mat-khi-nao)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-data-lifetime
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Ba chỗ ghi sau lần khởi động đầu

```bash
kubectl apply -f manifests/data-pvc.yaml -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=180s
kubectl get pods -l app=web -o wide
kubectl get pvc -o custom-columns-file=validation/pvc-columns.txt
kubectl get pv -o custom-columns-file=validation/pv-columns.txt

bash validation/show-data.sh
bash validation/check.sh web
```

### 2. Container khởi động lại

```bash
kubectl exec deploy/web -- sh -c 'kill 1'
kubectl wait pod -l app=web --timeout=60s \
  --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1
kubectl wait pod -l app=web --for=condition=Ready --timeout=60s

kubectl get pods -l app=web
bash validation/show-data.sh
```

### 3. Xoá pod: emptyDir theo UID của pod

```bash
bash validation/node-dirs.sh
kubectl delete pod -l app=web
kubectl rollout status deployment/web --timeout=120s
timeout 60 sh -c 'until [ "$(bash validation/node-dirs.sh | grep -c empty-dir)" = 1 ]; do
  sleep 1; done'

bash validation/node-dirs.sh
```

### 4. PVC sang pod mới, emptyDir bắt đầu lại

```bash
bash validation/show-data.sh
bash validation/check.sh web
```

### 5. Node giữ ổ đĩa mất liên lạc

```bash
kubectl get pods -l app=web -o wide --watch-only > /tmp/pods-watch.txt &
sleep 2; docker exec "$(bash validation/data-node.sh)" systemctl stop kubelet
bash validation/wait-pending.sh web 240
sleep 1; kill $!; cat /tmp/pods-watch.txt

timeout 60 sh -c 'until p=$(kubectl get pods -l app=web --field-selector=status.phase=Pending -o name)
  [ -n "$p" ] && bash validation/events.sh "$p" | grep -q FailedScheduling; do sleep 1; done'

kubectl get nodes -o custom-columns-file=validation/node-columns.txt
pod=$(kubectl get pods -l app=web --field-selector=status.phase=Pending -o name)
bash validation/events.sh "$pod"

docker exec "$(bash validation/data-node.sh)" \
  sh -c 'cat /var/local-path-provisioner/*_data/boot.log'

```

### 6. Node trở lại, pod chạy trên node cũ

```bash
docker exec "$(bash validation/data-node.sh)" systemctl start kubelet
kubectl rollout status deployment/web --timeout=240s
timeout 120 sh -c 'until [ "$(kubectl get pods -l app=web -o name | wc -l)" = 1 ]; do
  sleep 1; done'

kubectl get pods -l app=web -o wide
bash validation/show-data.sh
```

### 7. Xoá Deployment, PVC ở lại

```bash
kubectl delete deployment web
timeout 60 sh -c 'until [ -z "$(kubectl get pods -l app=web -o name)" ]; do
  sleep 1; done'

kubectl get pvc -o custom-columns-file=validation/pvc-columns.txt
kubectl apply -f manifests/web.yaml
kubectl rollout status deployment/web --timeout=180s
bash validation/show-data.sh
```

### 8. Xoá PVC, ổ đĩa mất theo

```bash
kubectl delete deployment web
kubectl delete pvc data

timeout 90 sh -c 'until [ -z "$(kubectl get pv -o name)" ]; do sleep 1; done'

kubectl get pv
for n in lab-worker lab-worker2; do
  echo "$n: $(docker exec "$n" ls -A /var/local-path-provisioner 2>/dev/null | wc -l) dirs"
done

```

### 9. Tự làm: Deployment report giữ log trên PVC

```bash
kubectl apply -f manifests/report.yaml
kubectl rollout status deployment/report --timeout=120s
bash validation/check.sh report
kubectl apply -f manifests/report-data-pvc.yaml
kubectl patch deployment report --patch-file manifests/report-volume-patch.yaml

kubectl rollout status deployment/report --timeout=180s
timeout 60 sh -c 'until [ "$(kubectl get pods -l app=report -o name | wc -l)" = 1 ]; do
  sleep 1; done'

kubectl delete pod -l app=report
kubectl rollout status deployment/report --timeout=120s
timeout 60 sh -c 'until [ "$(kubectl get pods -l app=report -o name | wc -l)" = 1 ]; do
  sleep 1; done'

bash validation/check.sh report
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/data-lifetime.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
