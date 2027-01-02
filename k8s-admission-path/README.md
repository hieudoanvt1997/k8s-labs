# ValidatingAdmissionPolicy cho pod: apply Deployment qua, pod bị chặn

Bài viết của lab này: [ValidatingAdmissionPolicy cho pod: apply Deployment qua, pod bị chặn](https://heyhieudvt.com/blog/validatingadmissionpolicy-cho-pod-apply-deployment-qua-pod-bi-chan)

Bản ngắn cùng chủ đề: [Vì sao kubectl apply thành công mà pod vẫn bị admission từ chối?](https://heyhieudvt.com/blog/kubectl-apply-chi-kiem-deployment-loi-tao-pod-nam-o-replicaset)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-admission-path
kubectl create namespace lab
kubectl label namespace lab team-label=required
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Luật đòi nhãn team

```bash
kubectl apply -f manifests/policy.yaml
timeout 60 bash -c 'until kubectl run probe --image=nginx --dry-run=server 2>&1 \
  | grep -q "denied request"; do sleep 1; done'

kubectl get validatingadmissionpolicy,validatingadmissionpolicybinding
kubectl get namespace lab --show-labels
bash validation/check.sh policy
```

### 2. Apply qua, không có pod

```bash
kubectl apply --dry-run=server -f manifests/web.yaml
kubectl apply -f manifests/web.yaml
kubectl wait --for=condition=ReplicaFailure deployment/web --timeout=60s
kubectl get deployment,replicaset -l app=web
kubectl get pods -l app=web
bash validation/check.sh web
```

### 3. Ai bị từ chối

```bash
kubectl get events --field-selector reason=FailedCreate --sort-by=.lastTimestamp \
  | sed -n '1p;$p'

rs=$(kubectl get replicaset -l app=web -o name)
bash validation/who-wrote.sh deployment/web "$rs"

```

### 4. Rollout quá hạn

```bash
kubectl rollout status deployment/web --timeout=120s
kubectl get deployment web -o \
  jsonpath='{range .status.conditions[*]}{.type}{" "}{.status}{" "}{.reason}{"\n"}{end}'

```

### 5. Nhãn vào pod template

```bash
diff manifests/web.yaml manifests/web-fixed.yaml
kubectl apply -f manifests/web-fixed.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl get replicaset -l app=web
kubectl get pods -l app=web -L team
bash validation/check.sh web
```

### 6. Job vướng cùng lỗi

```bash
kubectl apply -f manifests/report-job.yaml
bash validation/check.sh report
kubectl get events --field-selector involvedObject.kind=Job,reason=FailedCreate
kubectl apply -f manifests/report-job-fixed.yaml 2>&1 \
  | sed -E 's/(Invalid value: ).{40,}(: field is immutable)/\1...\2/'

kubectl delete job report
kubectl apply -f manifests/report-job-fixed.yaml
kubectl wait --for=condition=complete job/report --timeout=120s
bash validation/check.sh report
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/admission-path.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
