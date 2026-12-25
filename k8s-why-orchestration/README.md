# Kubernetes · Cấp 0 · Bài 1 · Thực hành: Kubernetes giải quyết vấn đề gì so với Docker

Bài viết của lab này: [Kubernetes · Cấp 0 · Bài 1 · Thực hành: Kubernetes giải quyết vấn đề gì so với Docker](https://heyhieudvt.com/blog/kubelet-chay-lai-container-chet-node-tat-chi-deployment-co-pod-moi)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 0 · Bài 1: Kubernetes giải quyết vấn đề gì so với Docker](https://heyhieudvt.com/blog/container-chet-thi-kubelet-lo-con-node-chet-thi-ai-chay-lai-pod)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-why-orchestration
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Hai pod giống nhau trên lab-worker

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml -f manifests/solo.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl wait --for=condition=Ready pod/solo --timeout=120s
kubectl get nodes
kubectl get pods -o wide
bash validation/check.sh before
```

### 2. Container chết, kubelet chạy lại trong cùng pod

```bash
kubectl get pods -l app=solo --watch-only --output-watch-events > /tmp/solo.txt &
sleep 2
cid=$(docker exec lab-worker crictl ps -q --label io.kubernetes.pod.name=solo)
pid=$(docker exec lab-worker crictl inspect -o go-template --template '{{.info.pid}}' "$cid")
docker exec lab-worker kill -9 "$pid"
kubectl wait pod/solo --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1 \
  --timeout=60s > /dev/null
kubectl wait pod/solo --for=condition=Ready --timeout=60s > /dev/null
sleep 1; kill $!; cat /tmp/solo.txt

kubectl get pods -o wide
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.name=solo
bash validation/check.sh restarted
```

### 3. Node tắt, control plane đánh dấu NotReady sau 50 giây

```bash
: > /tmp/pods.txt
kubectl get pods --watch-only --output-watch-events >> /tmp/pods.txt &
sleep 2; date +'%T  docker kill lab-worker' >> /tmp/pods.txt
docker kill lab-worker > /dev/null
kubectl wait deployment/web --for=condition=Available=False --timeout=150s > /dev/null
date +'%T  Deployment web: 0 pods available' >> /tmp/pods.txt
kubectl wait deployment/web --for=condition=Available --timeout=150s > /dev/null
date +'%T  Deployment web: available again' >> /tmp/pods.txt
sleep 1; kill $!; cat /tmp/pods.txt

kubectl get nodes
kubectl get node lab-worker \
  -o jsonpath='{range .status.conditions[?(@.type=="Ready")]}{.status}: {.message}{"\n"}{end}'

```

### 4. Chỉ pod của Deployment được tạo lại

```bash
kubectl get pods -o wide
bash validation/check.sh node-down
```

### 5. Event của từng thành phần

```bash
cols=REASON:.reason,COMPONENT:.reportingComponent,COUNT:.count,OBJECT:.involvedObject.name
kubectl get events --sort-by=.metadata.creationTimestamp -o custom-columns="$cols" \
  | grep -E '^(REASON|Scheduled|SuccessfulCreate|Started|NodeNotReady|TaintManagerEviction) '

```

### 6. Đưa solo vào một Deployment

```bash
kubectl apply -f manifests/solo-deployment.yaml
kubectl rollout status deployment/solo --timeout=120s
kubectl get pods -l app=solo -o wide
bash validation/check.sh solo-deployment
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/solo-deployment.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
