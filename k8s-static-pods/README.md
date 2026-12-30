# Kubernetes · Cấp 2 · Bài 4 · Thực hành: Static pod và mirror pod của kubelet

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 4 · Thực hành: Static pod và mirror pod của kubelet](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-4-thuc-hanh-static-pod-va-mirror-pod-cua-kubelet)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 4: Static pod và mirror pod của kubelet](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-4-static-pod-va-mirror-pod-cua-kubelet)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-static-pods
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Kubelet đọc manifest ở đâu

```bash
kubectl wait --for=condition=Ready node/lab-worker --timeout=120s

docker exec lab-worker grep staticPodPath /var/lib/kubelet/config.yaml
docker exec lab-control-plane ls /etc/kubernetes/manifests
docker exec lab-worker find /etc/kubernetes/manifests

cols='NAME:.metadata.name,OWNER:.metadata.ownerReferences[0].kind'
src='SOURCE:.metadata.annotations.kubernetes\.io/config\.source'
kubectl get pods -n kube-system -o custom-columns="$cols,$src"

bash validation/check.sh
```

### 2. Chép manifest vào node

```bash
docker cp manifests/web.yaml lab-worker:/etc/kubernetes/manifests/web.yaml
kubectl wait --for=create pod/web-lab-worker --timeout=120s
kubectl wait --for=condition=Ready pod/web-lab-worker --timeout=180s
kubectl get pods -o wide

bash validation/web-ids.sh | tee /tmp/ids-1.txt

bash validation/check.sh
```

### 3. Xoá pod bằng kubectl

```bash
kubectl get pods --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl delete pod web-lab-worker
kubectl wait --for=create pod/web-lab-worker --timeout=60s >/dev/null
kubectl wait --for=condition=Ready pod/web-lab-worker --timeout=60s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

bash validation/web-ids.sh | tee /tmp/ids-2.txt \
  | diff -U20 --label before --label after /tmp/ids-1.txt -

docker exec lab-worker journalctl -u kubelet -o cat --no-pager \
  | grep -E 'mirror pod|Trying to delete pod' | grep 'web-lab-worker' \
  | sed -E 's/^I[0-9]{4} ([0-9:]{8})[^]]*\] /\1 /; s/ podUID="[^"]*"//'

bash validation/check.sh
```

### 4. Đổi tên file để tắt static pod

```bash
m=/etc/kubernetes/manifests
kubectl get pods --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
docker exec lab-worker mv $m/web.yaml $m/web.yaml.bak
timeout 120 sh -c 'until grep -q ^ADDED /tmp/w.txt; do sleep 1; done'
kubectl wait --for=condition=Ready pod/web-lab-worker --timeout=120s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

docker exec lab-worker ls -A /etc/kubernetes/manifests
bash validation/web-ids.sh | diff -U20 --label before --label after /tmp/ids-2.txt -

bash validation/check.sh stopped
```

### 5. Đưa file ra khỏi thư mục

```bash
docker exec lab-worker mv /etc/kubernetes/manifests/web.yaml.bak /root/web.yaml
kubectl wait --for=delete pod/web-lab-worker --timeout=120s
docker exec lab-worker crictl ps --label io.kubernetes.pod.namespace=lab

bash validation/check.sh stopped
```

### 6. Chạy lại web từ bản v2

```bash
bash validation/check.sh v2
docker cp manifests/web-v2.yaml lab-worker:/etc/kubernetes/manifests/web.yaml
kubectl wait --for=create pod/web-lab-worker --timeout=120s
kubectl wait --for=condition=Ready pod/web-lab-worker --timeout=120s
kubectl get pods -L version

bash validation/check.sh v2
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/static-pod.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
