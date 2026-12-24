# Vì sao Job OnFailure chạm backoffLimit lại không còn pod?

Bài viết của lab này: [Vì sao Job OnFailure chạm backoffLimit lại không còn pod?](https://heyhieudvt.com/blog/vi-sao-job-onfailure-cham-backofflimit-lai-khong-con-pod)

Bản ngắn cùng chủ đề: [Cùng backoffLimit, vì sao Job OnFailure không còn pod để đọc log?](https://heyhieudvt.com/blog/cung-backofflimit-vi-sao-job-onfailure-khong-con-pod-de-doc-log)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-job-backofflimit
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Job OnFailure hỏng mà không còn pod

```bash
kubectl apply -f manifests/job-onfailure.yaml
kubectl wait --for=condition=Failed job/onfailure --timeout=180s
for i in $(seq 60); do
  left=$(kubectl get pods -l batch.kubernetes.io/job-name=onfailure \
    -o jsonpath='{.items[*].metadata.deletionTimestamp}')
  [ -z "$left" ] && break; sleep 1
done; [ -z "$left" ]

kubectl get job onfailure -o custom-columns=\
JOB:.metadata.name,REASON:'.status.conditions[?(@.type=="Failed")].reason'
echo "pods: $(kubectl get pods -l batch.kubernetes.io/job-name=onfailure -o name | wc -l)"

```

### 2. Script tự kiểm cho Job onfailure

```bash
bash validation/check.sh onfailure
```

### 3. Job controller xoá pod khi hết lượt

```bash
kubectl get events \
  --field-selector involvedObject.kind=Job,involvedObject.name=onfailure \
  -o custom-columns=FROM:.source.component,REASON:.reason,MESSAGE:.message \ \
  | { IFS= read -r h; echo "$h"; sort -k2,2; }

```

### 4. kubelet chạy lại container trong cùng pod

```bash
kubectl get events --field-selector involvedObject.kind=Pod,reason=Started \
  -o custom-columns=FROM:.source.component,REASON:.reason,COUNT:.count,MESSAGE:.message

```

### 5. Job Never để lại ba pod Failed

```bash
kubectl apply -f manifests/job-never.yaml
kubectl wait --for=condition=Failed job/never --timeout=180s
kubectl get pods -l batch.kubernetes.io/job-name=never \
  --sort-by=.metadata.creationTimestamp -o custom-columns=\
PHASE:.status.phase,\
RESTARTS:.status.containerStatuses[0].restartCount,\
EXIT:.status.containerStatuses[0].state.terminated.exitCode

```

### 6. Pod Failed giữ lại log

```bash
kubectl get events \
  --field-selector involvedObject.kind=Job,involvedObject.name=never \
  -o custom-columns=FROM:.source.component,REASON:.reason,MESSAGE:.message \ \
  | { IFS= read -r h; echo "$h"; sort -k2,2; }

kubectl logs -l batch.kubernetes.io/job-name=never
```

### 7. Script tự kiểm cho Job never

```bash
bash validation/check.sh never
```

### 8. Hai Job đặt cạnh nhau

```bash
kubectl get jobs --sort-by=.metadata.name -o custom-columns=\
JOB:.metadata.name,\
RESTART:.spec.template.spec.restartPolicy,\
BACKOFF:.spec.backoffLimit,\
FAILED:.status.failed,\
REASON:'.status.conditions[?(@.type=="Failed")].reason'

```

### 9. Tự làm: sửa Job import để còn log

```bash
kubectl apply -f manifests/job-import.yaml
kubectl wait --for=condition=Failed job/import --timeout=180s
bash validation/check.sh import
kubectl delete job import
sed 's/restartPolicy: OnFailure/restartPolicy: Never/' manifests/job-import.yaml \
  | kubectl apply -f -

kubectl wait --for=condition=Failed job/import --timeout=180s
bash validation/check.sh import
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/job-backofflimit.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
