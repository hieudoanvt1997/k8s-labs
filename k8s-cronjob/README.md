# Kubernetes · Cấp 1 · Bài 3 · Thực hành: CronJob khi lần chạy trước chưa xong và khi lỡ lịch

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 3 · Thực hành: CronJob khi lần chạy trước chưa xong và khi lỡ lịch](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-3-thuc-hanh-cronjob-khi-lan-chay-truoc-chua-xong)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 3: CronJob khi lần chạy trước chưa xong và khi lỡ lịch](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-3-cronjob-khi-lan-chay-truoc-chua-xong-va-khi-lo)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-cronjob
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Cụm đang có gì

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl run pull --restart=Never --command \
  --image=nginx@sha256:c15da6c91de8d2f436196f3a768483ad32c258ed4e1beb3d367a27ed67253e66 -- true
kubectl wait pod/pull --for=jsonpath='{.status.phase}'=Succeeded --timeout=180s
kubectl delete pod pull

kubectl apply -f manifests/report.yaml
kubectl get cronjobs
kubectl get jobs

bash validation/check.sh allow
```

### 2. Allow chạy chồng, Replace xoá Job cũ

```bash
kubectl apply -f manifests/overlap.yaml
kubectl wait cronjob/forbid-deadline --timeout=300s \
  --for=jsonpath='{.status.lastSuccessfulTime}' --for=jsonpath='{.status.active[0].name}'
t=$(kubectl get cronjob forbid-deadline -o jsonpath='{.status.lastScheduleTime}')
kubectl wait cronjob/allow cronjob/replace --for=jsonpath='{.status.lastScheduleTime}'="$t"

sched='SCHEDULED:.metadata.annotations.batch\.kubernetes\.io/cronjob-scheduled-timestamp'
times='CREATED:.metadata.creationTimestamp,FINISHED:.status.completionTime'
kubectl get jobs -l 'cronjob in (allow,replace)' \
  -o custom-columns="CRONJOB:.metadata.labels.cronjob,$sched,$times"

kubectl get events --field-selector involvedObject.name=replace --sort-by=.lastTimestamp \
  -o custom-columns=TIME:.lastTimestamp,FROM:.source.component,REASON:.reason,MESSAGE:.message

```

### 3. Forbid dời lần hẹn, hạn trễ bỏ lần hẹn

```bash
sched='SCHEDULED:.metadata.annotations.batch\.kubernetes\.io/cronjob-scheduled-timestamp'
times='CREATED:.metadata.creationTimestamp,FINISHED:.status.completionTime'
kubectl get jobs -l 'cronjob in (forbid,forbid-deadline)' \
  -o custom-columns="CRONJOB:.metadata.labels.cronjob,$sched,$times"

kubectl get events --field-selector involvedObject.kind=CronJob --sort-by=.lastTimestamp \
  -o custom-columns=TIME:.lastTimestamp,CRONJOB:.involvedObject.name,REASON:.reason,COUNT:.count \
  | grep -E '^TIME|forbid'

bash validation/check.sh allow
bash validation/check.sh forbid
bash validation/check.sh forbid-deadline

```

### 4. Lỡ nhiều lần hẹn chỉ bù một

```bash
timeout 70 sh -c 'until s=$(date +%S); [ "$s" -ge 20 ] && [ "$s" -le 35 ]; do sleep 1; done'
sed 's/suspend: true/suspend: false/' manifests/report.yaml | kubectl apply -f -
timeout 60 sh -c 'until kubectl get jobs -l cronjob=report -o name | grep -q .; do sleep 1; done'
kubectl wait --for=condition=Complete job -l cronjob=report --timeout=60s

kubectl get cronjobs report report-deadline -o custom-columns=\
CRONJOB:.metadata.name,CREATED:.metadata.creationTimestamp,LAST:.status.lastScheduleTime
sched='SCHEDULED:.metadata.annotations.batch\.kubernetes\.io/cronjob-scheduled-timestamp'
kubectl get jobs -l 'cronjob in (report,report-deadline)' \
  -o custom-columns="CRONJOB:.metadata.labels.cronjob,$sched,CREATED:.metadata.creationTimestamp"

```

### 5. Lần hẹn bị bỏ không để lại event

```bash
cols='FROM:.source.component,CRONJOB:.involvedObject.name,REASON:.reason,MESSAGE:.message'
kubectl get events --field-selector involvedObject.kind=CronJob --sort-by=.lastTimestamp \
  -o custom-columns="$cols" | grep -E '^FROM|report'

```

### 6. Sửa CronJob backup

```bash
kubectl apply -f manifests/backup.yaml
bash validation/check.sh backup
kubectl patch cronjob backup --type=merge \
  -p '{"spec":{"concurrencyPolicy":"Forbid","startingDeadlineSeconds":20}}'

bash validation/check.sh backup
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/cronjob.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
