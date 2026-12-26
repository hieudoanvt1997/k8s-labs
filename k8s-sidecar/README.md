# Kubernetes · Cấp 1 · Bài 6 · Thực hành: Sidecar container và vòng đời của pod trong Job

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 6 · Thực hành: Sidecar container và vòng đời của pod trong Job](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-6-thuc-hanh-sidecar-container-va-vong-doi-cua-pod)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 6: Sidecar container và vòng đời của pod trong Job](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-6-sidecar-container-va-vong-doi-cua-pod-trong-job)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-sidecar
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Job report-plain không hoàn tất

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/report-plain.yaml
timeout 120 sh -c 'until kubectl logs job/report-plain -c app 2>/dev/null \
  | grep -q "report done"; do sleep 1; done'
kubectl wait pods -l job-name=report-plain --timeout=60s \
  --for=jsonpath='{.status.containerStatuses[0].state.terminated.reason}'=Completed

kubectl get job report-plain
kubectl get pods -l job-name=report-plain

pod=$(kubectl get pods -l job-name=report-plain -o name)
j='job: active={.status.active} succeeded={.status.succeeded}{"\n"}'
kubectl get job report-plain -o jsonpath="$j"
ph='pod: phase={.status.phase}{"\n"}'
c='{range .status.containerStatuses[*]}container {.name}: ready={.ready}'
c="$c"' exit-code={.state.terminated.exitCode}{"\n"}{end}'
kubectl get "$pod" -o jsonpath="$ph$c"

bash validation/check.sh report-plain
```

### 2. app gọi trước khi proxy mở cổng

```bash
kubectl logs job/report-plain --all-containers --timestamps | sort \
  | awk '{$1=substr($1,12,8); print}' | grep -E '^[0-9:]+ (app|proxy):'

```

### 3. proxy là sidecar

```bash
kubectl get pods -l job-name=report-sidecar --watch-only --output-watch-events > /tmp/w.txt &
sleep 2
kubectl apply -f manifests/report-sidecar.yaml
kubectl wait job/report-sidecar --for=condition=Complete --timeout=120s >/dev/null
sleep 1; kill $!; cat /tmp/w.txt

kubectl get job report-sidecar
kubectl get pods -l job-name=report-sidecar

kubectl logs job/report-sidecar --all-containers --timestamps | sort \
  | awk '{$1=substr($1,12,8); print}' | grep -E '^[0-9:]+ (app|proxy):'

bash validation/check.sh report-sidecar
pod=$(kubectl get pods -l job-name=report-sidecar -o name)
j='job: active={.status.active} succeeded={.status.succeeded}{"\n"}'
kubectl get job report-sidecar -o jsonpath="$j"
ph='pod: phase={.status.phase}{"\n"}'
s='{range .status.initContainerStatuses[*]}sidecar {.name}: {.state.terminated.startedAt}'
s="$s"' -> {.state.terminated.finishedAt} exit-code={.state.terminated.exitCode}{"\n"}{end}'
c='{range .status.containerStatuses[*]}container {.name}: {.state.terminated.startedAt}'
c="$c"' -> {.state.terminated.finishedAt} exit-code={.state.terminated.exitCode}{"\n"}{end}'
kubectl get "$pod" -o jsonpath="$ph$s$c"

kubectl logs job/report-sidecar -c proxy | grep SIGQUIT
```

### 4. Sandbox và container trên node

```bash
docker exec lab-worker crictl pods --namespace lab | awk -F '  +' '{print $4, $3}'
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.namespace=lab \
  | awk -F '  +' '{print $8, $5, $6, $4}' | sort

```

### 5. Job backup hoàn tất sau khi log-shipper thành sidecar

```bash
kubectl apply -f manifests/backup.yaml
timeout 120 sh -c 'until kubectl logs job/backup -c backup 2>/dev/null \
  | grep -q "backup: done"; do sleep 1; done'
kubectl wait pods -l job-name=backup --timeout=60s \
  --for=jsonpath='{.status.containerStatuses[0].state.terminated.reason}'=Completed
kubectl get job backup
kubectl get pods -l job-name=backup

bash validation/check.sh backup
diff manifests/backup.yaml manifests/backup-fixed.yaml
kubectl apply -f manifests/backup-fixed.yaml 2>&1 \
  | sed -E 's/(Invalid value: ).{40,}(: field is immutable)/\1...\2/'

kubectl delete job backup
kubectl apply -f manifests/backup-fixed.yaml
kubectl wait job/backup --for=condition=Complete --timeout=120s

bash validation/check.sh backup
kubectl logs job/backup -c log-shipper
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/sidecar.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
