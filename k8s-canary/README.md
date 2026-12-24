# Tỉ lệ canary nằm ở EndpointSlice ready, không có trường nào ghi

Bài viết của lab này: [Tỉ lệ canary nằm ở EndpointSlice ready, không có trường nào ghi](https://heyhieudvt.com/blog/ti-le-canary-nam-o-endpointslice-ready-khong-co-truong-nao-ghi)

Bản ngắn cùng chủ đề: [Tỉ lệ canary 10% nằm ở đâu khi Service không có trường trọng số?](https://heyhieudvt.com/blog/ti-le-canary-10-nam-o-dau-khi-service-khong-co-truong-trong-so)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-canary
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Hai Deployment sau một Service, chỉ có số đếm

```bash
kubectl apply -f manifests/web.yaml -f manifests/client.yaml
kubectl rollout status deployment/web-stable --timeout=180s
kubectl rollout status deployment/web-canary --timeout=120s
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl apply -f manifests/service.yaml
for i in $(seq 60); do [ "$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' | grep -c true)" = 10 ] && exit 0; sleep 1; done; exit 1
kubectl get deployments -l app=web \
  -o custom-columns=DEPLOYMENT:.metadata.name,REPLICAS:.spec.replicas,READY:.status.readyReplicas
kubectl get service web -o jsonpath='{"\n"}selector: {.spec.selector}{"\n"}'
echo "ready endpoints of Service web:"
kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' |
  grep ' true$' | sed -E 's/-[a-z0-9]+-[a-z0-9]+ true$//' | sort | uniq -c

```

### 2. Mười nhánh luật, mỗi endpoint một phần mười

```bash
kubectl rollout status -n kube-system ds/kube-proxy --timeout=120s
for i in $(seq 30); do
  ok=1
  for p in $(kubectl get pods -n kube-system -l k8s-app=kube-proxy -o name); do
    n=$(kubectl exec -n kube-system "$p" -c kube-proxy -- iptables-save -t nat |
      grep -cE -- '^-A KUBE-SVC-.*/web -> .* -j KUBE-SEP-')
    [ "$n" = 10 ] || ok=0
  done
  [ "$ok" = 1 ] && exit 0; sleep 1; done; exit 1

{ kubectl get pods -l app=web \
    -o jsonpath='{range .items[*]}{.status.podIP}{" "}{.metadata.name}{"\n"}{end}'
  echo ---
  kubectl exec -n kube-system ds/kube-proxy -- iptables-save -t nat; } |
awk 'BEGIN {print "PROBABILITY     DEPLOYMENT"}
  /^---$/ {m=1; next}
  !m {sub(/-[a-z0-9]+-[a-z0-9]+$/, "", $2); d[$1]=$2; next}
  /^-A KUBE-SVC-.*\/web -> / {
    ip=$0; sub(/.*\/web -> /, "", ip); sub(/:.*/, "", ip)
    p="-"; if (match($0, /--probability [0-9.]+/)) p=substr($0, RSTART+14, RLENGTH-14)
    printf "%-15s %s\n", p, d[ip]}'

```

### 3. Đo 1000 kết nối mới

```bash
kubectl exec client -- sh -c 'for i in $(seq 1000); do curl -s -m 2 http://web; done' |
  cut -d' ' -f1 | sort | uniq -c

bash validation/check.sh 10
```

### 4. Thu nhỏ stable, mẫu số đổi

```bash
kubectl scale deployment web-stable --replicas=3
for i in $(seq 60); do [ "$(kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' | grep -c true)" = 4 ] && exit 0; sleep 1; done; exit 1
for i in $(seq 30); do
  ok=1
  for p in $(kubectl get pods -n kube-system -l k8s-app=kube-proxy -o name); do
    n=$(kubectl exec -n kube-system "$p" -c kube-proxy -- iptables-save -t nat |
      grep -cE -- '^-A KUBE-SVC-.*/web -> .* -j KUBE-SEP-')
    [ "$n" = 4 ] || ok=0
  done
  [ "$ok" = 1 ] && exit 0; sleep 1; done; exit 1

kubectl get deployments -l app=web \
  -o custom-columns=DEPLOYMENT:.metadata.name,REPLICAS:.spec.replicas,READY:.status.readyReplicas
kubectl get service web -o jsonpath='{"\n"}selector: {.spec.selector}{"\n"}'
echo "ready endpoints of Service web:"
kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' |
  grep ' true$' | sed -E 's/-[a-z0-9]+-[a-z0-9]+ true$//' | sort | uniq -c

```

### 5. Canary nhận một phần tư

```bash
kubectl exec client -- sh -c 'for i in $(seq 1000); do curl -s -m 2 http://web; done' |
  cut -d' ' -f1 | sort | uniq -c

bash validation/check.sh 10
```

### 6. Đưa stable về 9 pod, canary về 1/10

```bash
kubectl scale deployment web-stable --replicas=9
kubectl rollout status deployment/web-stable --timeout=180s
for i in $(seq 30); do
  ok=1
  for p in $(kubectl get pods -n kube-system -l k8s-app=kube-proxy -o name); do
    n=$(kubectl exec -n kube-system "$p" -c kube-proxy -- iptables-save -t nat |
      grep -cE -- '^-A KUBE-SVC-.*/web -> .* -j KUBE-SEP-')
    [ "$n" = 10 ] || ok=0
  done
  [ "$ok" = 1 ] && exit 0; sleep 1; done; exit 1

bash validation/check.sh 10
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/canary.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
