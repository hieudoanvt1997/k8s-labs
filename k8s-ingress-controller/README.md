# Ingress chỉ là dữ liệu cho tới khi controller dựng luật định tuyến

Bài viết của lab này: [Ingress chỉ là dữ liệu cho tới khi controller dựng luật định tuyến](https://heyhieudvt.com/blog/ingress-chi-la-du-lieu-cho-toi-khi-controller-dung-luat-dinh-tuyen)

Bản ngắn cùng chủ đề: [API server chỉ lưu Ingress, controller khớp class mới dựng luật](https://heyhieudvt.com/blog/api-server-chi-luu-ingress-controller-khop-class-moi-dung-luat)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-ingress-controller
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Ingress không có ai đọc

```bash
kubectl apply -f manifests/web.yaml
kubectl wait --for=condition=Available deploy/web --timeout=120s
kubectl apply -f manifests/ingress-web.yaml
kubectl get ingress web
kubectl get ingressclass
kubectl get ingress web -o \
  jsonpath='{range .metadata.managedFields[*]}{.manager} {.operation} {.subresource}{"\n"}{end}'

bash validation/check.sh web
```

### 2. Controller nhận Ingress và ghi status

```bash
kubectl apply -f manifests/traefik.yaml
kubectl wait -n ingress --for=condition=Available deploy/traefik --timeout=180s
kubectl wait --for=jsonpath='{.status.loadBalancer.ingress}' ingress/web --timeout=60s
kubectl get ingress web
kubectl get ingress web -o \
  jsonpath='{range .metadata.managedFields[*]}{.manager} {.operation} {.subresource}{"\n"}{end}'

bash validation/check.sh web
```

### 3. Ingress thành router trong bộ nhớ của Traefik

```bash
kubectl exec -n ingress deploy/traefik -- \
  wget -qO- 'http://127.0.0.1:8080/api/http/routers?search=@kubernetes' \
  | grep -o '"service":"[^"]*"\|"rule":"\([^"\\]\|\\.\)*"\|"name":"[^"]*@kubernetes"' \
  | sed 's/\\u0026/\&/g; s/\\"/"/g'

```

### 4. Request đi qua Traefik tới pod web

```bash
kubectl apply -f manifests/client.yaml
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl exec client -- curl -sS -H 'Host: web.example' http://traefik.ingress
```

### 5. Sai class thì controller bỏ qua, không báo lỗi

```bash
kubectl apply -f manifests/ingress-shop.yaml
kubectl exec client -- sh -c 'for i in $(seq 15); do c=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: shop.example" http://traefik.ingress); [ "$c" = 200 ] && exit 1; sleep 1; done; exit 0'
kubectl exec client -- curl -s -o /dev/null -w '%{http_code}\n' \
  -H 'Host: shop.example' http://traefik.ingress

kubectl get ingress -o custom-columns=NAME:.metadata.name,CLASS:.spec.ingressClassName,\
HOST:.spec.rules[0].host,ADDRESS:.status.loadBalancer.ingress[0].ip

bash validation/check.sh shop
```

### 6. Sửa class, backend giữ nguyên

```bash
kubectl get ingressclass
kubectl patch ingress shop --type=merge -p '{"spec":{"ingressClassName":"traefik"}}'
bash validation/check.sh shop
kubectl exec client -- curl -sS -H 'Host: shop.example' http://traefik.ingress
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/ingress-controller.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
