# Kubernetes · Cấp 1 · Bài 28 · Thực hành: Cài đặt, nâng cấp và rollback ứng dụng bằng Helm

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 28 · Thực hành: Cài đặt, nâng cấp và rollback ứng dụng bằng Helm](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-28-thuc-hanh-cai-dat-nang-cap-va-rollback-ung-dun)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 28: Cài đặt, nâng cấp và rollback ứng dụng bằng Helm](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-28-cai-dat-nang-cap-va-rollback-ung-dung-bang-hel)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).
- jq.
- helm v4.3.3: [gói Linux amd64](https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz), sha256 `6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656`.

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-helm-basics
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Helm vừa để lại gì trong cụm, và upgrade lên v2

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
helm install web charts/web --wait --timeout 120s
helm list
kubectl get secrets -L version,status

bash validation/check.sh v2
helm upgrade web charts/web --set message=v2 --wait --timeout 120s
kubectl get secrets -L version,status
helm history web

bash validation/check.sh v2
```

### 2. Một lần upgrade hỏng

```bash
helm upgrade web charts/web --set message=v3 --set memory=64Gi --wait --timeout 30s \
  2>&1 | grep -v 'level=WARN'

kubectl get secrets -L version,status
kubectl get pods -l app=web

bash validation/check.sh v2
```

### 3. Rollback về revision 2

```bash
helm rollback web 2 --wait --timeout 120s
timeout 60 bash -c 'while kubectl get pods -l app=web | grep -q Pending; do sleep 1; done'
helm history web
kubectl get pods -l app=web

for r in 2 3 4; do
  v=$(helm get values web --revision "$r" -o json)
  echo "revision $r: $v"
done

bash validation/check.sh v2
```

### 4. Trong Secret có gì, và rollback đụng tới object nào

```bash
for v in 2 3 4; do
  kubectl get secret "sh.helm.release.v1.web.v$v" -o jsonpath='{.data.release}' \
    | base64 -d | base64 -d | gunzip \
    | jq -c '{version, status: .info.status,
              memory: (.manifest | capture("memory: (?<m>\\S+)").m)}'
done

kubectl get deployment web -o jsonpath='{.metadata.labels}{"\n"}{.metadata.annotations}{"\n"}'
jp='{range .metadata.managedFields[*]}{.manager} {.operation}{"\n"}{end}'
kubectl get deployment web --show-managed-fields -o jsonpath="$jp" | sort

c='.spec.template.spec.containers[0]'
cols="NAME:.metadata.name,DESIRED:.spec.replicas,MESSAGE:$c.env[0].value"
kubectl get replicasets -l app=web -o custom-columns="$cols,MEMORY:$c.resources.requests.memory"
kubectl get pods -l app=web

```

### 5. Đưa v3 lên đúng cách

```bash
bash validation/check.sh v3
helm upgrade web charts/web --set message=v3 --set memory=64Gi
bash validation/check.sh v3
old=$(kubectl get pods -l app=web -o name)
helm upgrade web charts/web --set message=v3 --wait --timeout 120s
kubectl wait --for=delete $old --timeout=60s >/dev/null

bash validation/check.sh v3
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/helm.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
