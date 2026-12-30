# Kubernetes · Cấp 2 · Bài 3 · Thực hành: Kubelet, CRI và containerd khi dựng và gỡ lỗi pod

Bài viết của lab này: [Kubernetes · Cấp 2 · Bài 3 · Thực hành: Kubelet, CRI và containerd khi dựng và gỡ lỗi pod](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-3-thuc-hanh-kubelet-cri-va-containerd-khi-dung-va)

Bản ngắn cùng chủ đề: [Kubernetes · Cấp 2 · Bài 3: Kubelet, CRI và containerd khi dựng và gỡ lỗi pod](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-3-kubelet-cri-va-containerd-khi-dung-va-go-loi-po)

## Chuẩn bị

- Kubernetes 1.36.4, kind v0.33.0, kubectl 1.36 (lệch một bản minor so với cụm vẫn được), git.
- Docker (kind chạy node trong container).

```bash
git clone https://github.com/hieudoanvt1997/k8s-labs.git
cd k8s-labs
kind create cluster --name lab --config kind/1.36.4.yaml --wait 180s
kubectl wait --for=condition=Ready nodes --all --timeout=180s
cd k8s-kubelet-cri
kubectl create namespace lab
kubectl config set-context --current --namespace lab
```

Tên pod, IP và thời gian trên máy bạn sẽ khác với bài viết.

## Các bước

### 1. Node có gì trước khi có pod

```bash
timeout 60 sh -c 'until kubectl get serviceaccount default >/dev/null 2>&1; do sleep 1; done'

cols=NAME:.metadata.name,KUBELET:.status.nodeInfo.kubeletVersion
kubectl get nodes -o custom-columns="$cols,RUNTIME:.status.nodeInfo.containerRuntimeVersion"
docker exec lab-worker grep containerRuntimeEndpoint /var/lib/kubelet/config.yaml
docker exec lab-worker cat /etc/crictl.yaml

docker exec lab-worker crictl pods \
  | awk -F '  +' '{printf "%-15s %-9s %-19s %s\n", $1, $3, $4, $5}'

bash validation/check.sh
```

### 2. Kubelet dựng pod web

```bash
kubectl apply -f manifests/web.yaml
kubectl wait pod/web --for=condition=Ready --timeout=180s

bash validation/cri-calls.sh web
cols=SOURCE:.source.component,REASON:.reason,MESSAGE:.message
kubectl get events --field-selector involvedObject.name=web \
  --sort-by=.metadata.creationTimestamp -o custom-columns="$cols"

bash validation/check.sh
```

### 3. Sandbox và container trên node

```bash
docker exec lab-worker crictl pods --namespace lab \
  | awk -F '  +' '{printf "%-15s %-9s %s\n", $1, $3, $4}'
docker exec lab-worker crictl ps --label io.kubernetes.pod.namespace=lab \
  | awk -F '  +' '{printf "%-14s %-8s %-5s %-8s %-14s %s\n", $1, $4, $5, $6, $7, $8}'
kubectl get pod web -o custom-columns=NAME:.metadata.name,IP:.status.podIP,NODE:.spec.nodeName

sb=$(docker exec lab-worker crictl pods -q --name '^web$' --namespace lab)
c=$(docker exec lab-worker crictl ps -q --name '^web$' --pod "$sb")
t='sandbox pid={{.info.pid}} ip={{.status.network.ip}} image={{.info.image}}'
docker exec lab-worker crictl inspectp -o go-template --template "$t" "$sb"
p=$(docker exec lab-worker crictl inspectp -o go-template --template '{{.info.pid}}' "$sb")
q=$(docker exec lab-worker crictl inspect -o go-template --template '{{.info.pid}}' "$c")
docker exec lab-worker ps -o pid,ppid,comm -p "$p,$q"
n='{{.type}}{{with index . "path"}} {{.}}{{end}}{{"\n"}}'
docker exec lab-worker crictl inspect -o go-template \
  --template "{{range .info.runtimeSpec.linux.namespaces}}$n{{end}}" "$c"

```

### 4. Container chết, sandbox ở lại

```bash
kubectl exec web -- nginx -s quit 2>&1
kubectl wait pod/web --for=jsonpath='{.status.containerStatuses[0].restartCount}'=1 \
  --timeout=60s
kubectl wait pod/web --for=condition=Ready --timeout=60s

docker exec lab-worker crictl ps -a --label io.kubernetes.pod.name=web \
  | awk -F '  +' '{printf "%-14s %-8s %-5s %-8s %-14s %s\n", $1, $4, $5, $6, $7, $8}'
bash validation/cri-calls.sh web

```

### 5. Hai pod kẹt ở hai lời gọi khác nhau

```bash
kubectl apply -f manifests/wrong-tag.yaml -f manifests/wrong-cmd.yaml
w='{.status.containerStatuses[?(@.name=="app")].state.waiting.reason}'
kubectl wait pod/wrong-tag --for=jsonpath="$w"=ImagePullBackOff --timeout=120s
l='{.status.containerStatuses[?(@.name=="app")].lastState.terminated.reason}'
kubectl wait pod/wrong-cmd --for=jsonpath="$l"=StartError --timeout=120s

kubectl get pods -o wide
docker exec lab-worker crictl pods --namespace lab \
  | awk -F '  +' '{printf "%-15s %-9s %s\n", $1, $3, $4}'
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.namespace=lab \
  | awk -F '  +' '{printf "%-14s %-8s %-5s %-8s %-14s %s\n", $1, $4, $5, $6, $7, $8}'

echo '# wrong-tag'
bash validation/cri-calls.sh wrong-tag | head -n 6
echo '# wrong-cmd'
bash validation/cri-calls.sh wrong-cmd | head -n 10

bash validation/check.sh
```

### 6. Sửa từng pod ở đúng lời gọi hỏng

```bash
kubectl apply -f manifests/wrong-tag-v2.yaml
kubectl wait pod/wrong-tag --for=condition=Ready --timeout=120s
bash validation/cri-calls.sh wrong-tag | tail -n 4
docker exec lab-worker crictl pods --name '^wrong-tag$' --namespace lab \
  | awk -F '  +' '{printf "%-15s %-9s %s\n", $1, $3, $4}'

kubectl apply -f manifests/wrong-cmd-v2.yaml 2>&1 | head -n 1 | cut -d'`' -f1

kubectl delete pod wrong-cmd
kubectl apply -f manifests/wrong-cmd-v2.yaml
kubectl wait pod/wrong-cmd --for=condition=Ready --timeout=120s
bash validation/cri-calls.sh wrong-cmd | grep -E 'PodSandbox .*returns'

bash validation/check.sh
```

### 7. Pod no-config không có container nào

```bash
kubectl apply -f manifests/no-config.yaml
w='{.status.containerStatuses[?(@.name=="app")].state.waiting.reason}'
kubectl wait pod/no-config --for=jsonpath="$w"=CreateContainerConfigError --timeout=60s

bash validation/check.sh
bash validation/cri-calls.sh no-config
docker exec lab-worker crictl ps -a --label io.kubernetes.pod.name=no-config \
  | awk -F '  +' '{printf "%-14s %-8s %-5s %-8s %-14s %s\n", $1, $4, $5, $6, $7, $8}'

kubectl apply -f manifests/settings.yaml
kubectl wait pod/no-config --for=condition=Ready --timeout=120s
bash validation/cri-calls.sh no-config

bash validation/check.sh
```

## Kiểm tra

Script trả 0 khi mọi phép kiểm đạt, mã khác cho biết hỏng ở đâu (xem đầu file).

```bash
bash validation/cri.sh lab
```

## Dọn dẹp

```bash
kind delete cluster --name lab
```
