# Vì sao Job OnFailure chạm backoffLimit lại không còn pod?

Lab của một bài trên blog: https://heyhieudvt.com/blog/category/kubernetes

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl cùng phiên bản với cụm.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml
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
for i in $(seq 60); do [ -z "$(kubectl get pods -l batch.kubernetes.io/job-name=onfailure -o jsonpath='{.items[*].metadata.deletionTimestamp}')" ] && exit 0; sleep 1; done; exit 1
kubectl get job onfailure -o custom-columns='JOB:.metadata.name,REASON:.status.conditions[?(@.type=="Failed")].reason' && echo "pods: $(kubectl get pods -l batch.kubernetes.io/job-name=onfailure -o name | wc -l)"
```

### 2. Job controller xoá pod khi hết lượt

```bash
kubectl get events --field-selector involvedObject.kind=Job,involvedObject.name=onfailure -o custom-columns=FROM:.source.component,REASON:.reason,MESSAGE:.message | { IFS= read -r h; echo "$h"; sort -k2,2; }
```

### 3. kubelet chạy lại container trong cùng pod

```bash
kubectl get events --field-selector involvedObject.kind=Pod,reason=Started -o custom-columns=FROM:.source.component,REASON:.reason,COUNT:.count,MESSAGE:.message
```

### 4. Job Never để lại ba pod Failed

```bash
kubectl apply -f manifests/job-never.yaml
kubectl wait --for=condition=Failed job/never --timeout=180s
kubectl get pods -l batch.kubernetes.io/job-name=never --sort-by=.metadata.creationTimestamp -o custom-columns=PHASE:.status.phase,RESTARTS:.status.containerStatuses[0].restartCount,EXIT:.status.containerStatuses[0].state.terminated.exitCode
```

### 5. Pod Failed giữ lại log

```bash
kubectl get events --field-selector involvedObject.kind=Job,involvedObject.name=never -o custom-columns=FROM:.source.component,REASON:.reason,MESSAGE:.message | { IFS= read -r h; echo "$h"; sort -k2,2; }
kubectl logs -l batch.kubernetes.io/job-name=never
```

### 6. Hai Job đặt cạnh nhau

```bash
kubectl get jobs --sort-by=.metadata.name -o custom-columns='JOB:.metadata.name,RESTART:.spec.template.spec.restartPolicy,BACKOFF:.spec.backoffLimit,FAILED:.status.failed,REASON:.status.conditions[?(@.type=="Failed")].reason'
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
