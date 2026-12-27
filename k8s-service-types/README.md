# Kubernetes · Cấp 1 · Bài 14 · Thực hành: Ba kiểu Service ClusterIP, NodePort và LoadBalancer

Bài viết của lab này: [Kubernetes · Cấp 1 · Bài 14 · Thực hành: Ba kiểu Service ClusterIP, NodePort và LoadBalancer](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-14-thuc-hanh-ba-kieu-service-clusterip-nodeport-v)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 1 · Bài 14: Ba kiểu Service ClusterIP, NodePort và LoadBalancer](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-14-ba-kieu-service-clusterip-nodeport-va-loadbala)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-service-types
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Service web khi chỉ có ClusterIP

```bash
kubectl wait --for=create serviceaccount/default --timeout=30s
kubectl apply -f manifests/web.yaml
kubectl apply -f manifests/web-svc.yaml
kubectl apply -f manifests/client.yaml
kubectl rollout status deployment/web --timeout=120s
kubectl wait pod/client --for=condition=Ready --timeout=120s

docker rm --force outside >/dev/null 2>&1
docker run -d --rm --name outside --network kind --cap-add NET_ADMIN \
  alpine@sha256:49340b346798875b5592e5d420241f2f9cfba5f47e62ebb1446a1b34734e898f \
  sleep 3600 >/dev/null

kubectl get service web
kubectl get pods -o custom-columns=POD:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName
nodes='NODE:.metadata.name,INTERNAL-IP:.status.addresses[?(@.type=="InternalIP")].address'
kubectl get nodes -o custom-columns="$nodes"

kubectl exec client -- curl -s -m 3 http://web
ip=$(kubectl get service web -o jsonpath='{.spec.clusterIP}')
docker exec outside wget -qO- -T 3 "http://$ip" 2>&1; echo "exit code $?"

bash validation/check.sh outside
```

### 2. Đổi Service web sang NodePort

```bash
diff manifests/web-svc.yaml manifests/web-svc-nodeport.yaml
kubectl apply -f manifests/web-svc-nodeport.yaml
kubectl get service web

timeout 60 sh -c 'until docker exec lab-worker2 iptables-save -t nat |
  grep -q "KUBE-NODEPORTS.*lab/web"; do sleep 1; done'

port=$(kubectl get service web -o jsonpath='{.spec.ports[0].nodePort}')
addr='{.status.addresses[?(@.type=="InternalIP")].address}'
printf '%-18s ' outside; docker exec outside hostname -i
for node in lab-control-plane lab-worker lab-worker2; do
  ip=$(kubectl get node "$node" -o jsonpath="$addr")
  printf '%-18s %s  ' "$node" "$ip:$port"
  docker exec outside wget -qO- -T 3 "http://$ip:$port" 2>&1
done

bash validation/check.sh outside
```

### 3. Luật kube-proxy cho nodePort

```bash
docker exec lab-worker2 iptables-save -t nat | grep -E 'lab/web|^-A KUBE-EXT-'

```

### 4. LoadBalancer khi cụm không có bộ cân bằng tải

```bash
diff manifests/web-svc-nodeport.yaml manifests/web-svc-lb.yaml
kubectl apply -f manifests/web-svc-lb.yaml
lb='{.status.loadBalancer.ingress}'
kubectl wait service/web --for=jsonpath="$lb" --timeout=20s 2>&1
kubectl get service web

mf='{range .metadata.managedFields[*]}{.manager} {.operation} {.subresource}{"\n"}{end}'
kubectl get service web --show-managed-fields -o jsonpath="$mf"
kubectl get pods -n kube-system -o custom-columns=POD:.metadata.name

bash validation/check.sh lb
```

### 5. Đóng vai bộ cân bằng tải

```bash
lb='{"status":{"loadBalancer":{"ingress":[{"ip":"203.0.113.10"}]}}}'
kubectl patch service web --subresource=status --type=merge -p "$lb"
kubectl get service web
mf='{range .metadata.managedFields[*]}{.manager} {.operation} {.subresource}{"\n"}{end}'
kubectl get service web --show-managed-fields -o jsonpath="$mf"

timeout 60 sh -c 'until docker exec lab-worker2 iptables-save -t nat |
  grep -q "lab/web loadbalancer IP"; do sleep 1; done'

docker exec outside wget -qO- -T 3 http://203.0.113.10 2>&1; echo "exit code $?"
docker exec lab-worker2 iptables-save -t nat | grep 'lab/web loadbalancer IP'

addr='{.status.addresses[?(@.type=="InternalIP")].address}'
node_ip=$(kubectl get node lab-worker2 -o jsonpath="$addr")
docker exec outside ip route add 203.0.113.10/32 via "$node_ip"
docker exec outside wget -qO- -T 3 http://203.0.113.10

bash validation/check.sh lb
```

### 6. externalTrafficPolicy Local

```bash
diff manifests/web-svc-lb.yaml manifests/web-svc-local.yaml
kubectl apply -f manifests/web-svc-local.yaml
timeout 60 sh -c 'until docker exec lab-worker2 iptables-save -t filter |
  grep -q "lab/web has no local endpoints"; do sleep 1; done'

port=$(kubectl get service web -o jsonpath='{.spec.ports[0].nodePort}')
addr='{.status.addresses[?(@.type=="InternalIP")].address}'
printf '%-12s ' outside; docker exec outside hostname -i
for node in lab-worker lab-worker2; do
  ip=$(kubectl get node "$node" -o jsonpath="$addr")
  printf '%-12s %s  ' "$node" "$ip:$port"
  docker exec outside wget -qO- -T 3 "http://$ip:$port" 2>&1 || echo "exit code $?"
done

bash validation/check.sh local
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/service-types.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
