# Vì sao pod StatefulSet tạo lại đổi IP nhưng vẫn giữ PVC và tên DNS?

Bài viết của lab này: [Vì sao pod StatefulSet tạo lại đổi IP nhưng vẫn giữ PVC và tên DNS?](https://heyhieudvt.com/blog/vi-sao-pod-statefulset-tao-lai-doi-ip-nhung-van-giu-pvc-va-ten-dns)

Bản ngắn cùng chủ đề: [Pod StatefulSet tạo lại: giữ tên và PVC, đổi UID và IP](https://heyhieudvt.com/blog/pod-statefulset-tao-lai-giu-ten-va-pvc-doi-uid-va-ip)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-statefulset-identity
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. StatefulSet controller dựng danh tính pod từ tên

```bash
kubectl apply -f manifests/web.yaml -f manifests/client.yaml
kubectl wait --for=jsonpath='{.status.readyReplicas}'=2 statefulset/web --timeout=180s
kubectl wait --for=condition=Ready pod/client --timeout=120s
kubectl get pods -l app=web --sort-by=.metadata.name -o custom-columns=\
'POD:.metadata.name',\
'HOSTNAME:.spec.hostname',\
'SUBDOMAIN:.spec.subdomain',\
'INDEX:.metadata.labels.apps\.kubernetes\.io/pod-index',\
'PVC:.spec.volumes[?(@.name=="data")].persistentVolumeClaim.claimName'

bash validation/check.sh web-0
```

### 2. Pod tạo lại cùng tên là một pod mới

```bash
kubectl get pod web-0 -o custom-columns=POD:.metadata.name,UID:.metadata.uid,IP:.status.podIP
kubectl exec client -- \
  curl -sS "http://$(kubectl get pod web-0 -o jsonpath='{.status.podIP}')/boot.txt"

kubectl delete pod web-0
kubectl wait --for=create pod/web-0 --timeout=60s
kubectl wait --for=condition=Ready pod/web-0 --timeout=120s

kubectl get pod web-0 -o custom-columns=POD:.metadata.name,UID:.metadata.uid,IP:.status.podIP
```

### 3. Thiếu headless Service thì không có tên DNS của pod

```bash
kubectl exec client -- sh -c \
  'getent ahostsv4 web-0.web || echo "getent exit $?: web-0.web not found"'

kubectl get statefulset web -o jsonpath='{.spec.serviceName}{"\n"}'; \
kubectl get service web

```

### 4. Tên web-0.web lấy từ trường hostname trong EndpointSlice

```bash
kubectl apply -f manifests/web-svc.yaml
for i in $(seq 45); do
  kubectl exec client -- getent ahostsv4 web-0.web >/dev/null && break
  sleep 2
done

kubectl get endpointslices -l kubernetes.io/service-name=web -o jsonpath=\
'{range .items[*].endpoints[*]}{.hostname}{"  "}{.addresses[0]}{"  "}'\
'{.targetRef.name}{"\n"}{end}' | sort

kubectl exec client -- getent ahostsv4 web-0.web | head -1; \
echo "IP of pod web-0: $(kubectl get pod web-0 -o jsonpath='{.status.podIP}')"

```

### 5. Dữ liệu trên PVC sống qua lần xoá pod

```bash
kubectl exec client -- curl -sS http://web-0.web/boot.txt
```

### 6. Controller tạo PVC một lần, tạo pod nhiều lần

```bash
kubectl get pvc/data-web-0 pod/web-0 -o custom-columns=\
'KIND:.kind',\
'NAME:.metadata.name',\
'CREATED:.metadata.creationTimestamp',\
'CLAIM:.spec.volumes[?(@.name=="data")].persistentVolumeClaim.claimName'

kubectl get events --field-selector involvedObject.kind=StatefulSet \
  --sort-by=.message -o custom-columns=FROM:.source.component,COUNT:.count,MESSAGE:.message

bash validation/check.sh web-0
```

### 7. PV của local-path ghim pod vào một node

```bash
kubectl get pvc data-web-0 -o jsonpath=\
'PVC data-web-0  selected-node={.metadata.annotations.volume\.kubernetes\.io/selected-node}'\
'  owner={.metadata.ownerReferences[*].kind}{"\n"}'; \
kubectl get pv "$(kubectl get pvc data-web-0 -o jsonpath='{.spec.volumeName}')" -o jsonpath=\
'PV  nodeAffinity={.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].key}'\
' in {.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[*]}'\
'  reclaim={.spec.persistentVolumeReclaimPolicy}{"\n"}'; \
kubectl get pod web-0 -o jsonpath='pod web-0  node={.spec.nodeName}{"\n"}'

```

### 8. Tự làm: web-1 tạo lại giữ dữ liệu của chính nó

```bash
bash validation/check.sh web-1
kubectl delete pod web-1
bash validation/check.sh web-1
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/statefulset-identity.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
