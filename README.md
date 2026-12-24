# k8s-labs

Lab chạy được của các bài Kubernetes trên blog: https://heyhieudvt.com/blog/category/kubernetes

Mỗi thư mục là một bài: manifest, script kiểm tra và README đi từ chuẩn bị cụm kind tới dọn dẹp.
Output trong bài viết lấy từ một lần chạy thật của đúng các file này.

| Thư mục | Bài | Kubernetes |
|---|---|---|
| [k8s-actor-chain](k8s-actor-chain/) | Thành phần nào làm việc gì: khi hỏng thì đọc log ở đâu | 1.36.4 |
| [k8s-admission-path](k8s-admission-path/) | ValidatingAdmissionPolicy cho pod: apply Deployment qua, pod bị chặn | 1.36.4 |
| [k8s-blue-green](k8s-blue-green/) | Đổi selector của Service sang green: vì sao kết nối cũ vẫn tới blue? | 1.36.4 |
| [k8s-canary](k8s-canary/) | Tỉ lệ canary nằm ở EndpointSlice ready, không có trường nào ghi | 1.36.4 |
| [k8s-configmap-reload](k8s-configmap-reload/) | Sửa ConfigMap không làm Deployment rollout, kubelet chỉ thay file | 1.36.4 |
| [k8s-data-lifetime](k8s-data-lifetime/) | emptyDir, PVC và filesystem container: dữ liệu mất khi nào? | 1.36.4 |
| [k8s-deployment-basics](k8s-deployment-basics/) | kubectl apply trả về rồi, nhưng chưa có gì chạy | 1.36.4 |
| [k8s-env-vs-volume](k8s-env-vs-volume/) | Vì sao sửa ConfigMap chỉ cập nhật volume mà bỏ qua env và subPath? | 1.36.4 |
| [k8s-ingress-controller](k8s-ingress-controller/) | Ingress chỉ là dữ liệu cho tới khi controller dựng luật định tuyến | 1.36.4 |
| [k8s-job-backofflimit](k8s-job-backofflimit/) | Vì sao Job OnFailure chạm backoffLimit lại không còn pod? | 1.36.4 |
| [k8s-labels-selectors](k8s-labels-selectors/) | Đổi một nhãn và pod rời khỏi controller đang quản nó | 1.36.4 |
| [k8s-logs-previous](k8s-logs-previous/) | kubectl logs --previous chỉ lùi một lần chạy vì kubelet xoá log cũ | 1.36.4 |
| [k8s-namespace-boundary](k8s-namespace-boundary/) | Namespace là phạm vi tên, không phải ranh giới mạng | 1.36.4 |
| [k8s-pod-security-baseline](k8s-pod-security-baseline/) | Pod Security Admission: cưỡng chế bốn thiết lập bảo mật tại tầng API server | 1.36.4 |
| [k8s-probes](k8s-probes/) | Liveness probe hỏng: kubelet khởi động lại container trong cùng pod | 1.36.4 |
| [k8s-pvc-binding](k8s-pvc-binding/) | Pod Pending vì PVC: lỗi StorageClass chỉ hiện trong event của PVC | 1.36.4 |
| [k8s-qos-eviction](k8s-qos-eviction/) | Node thiếu RAM: kubelet evict theo mức vượt request, không theo QoS | 1.36.4 |
| [k8s-rbac-get-list](k8s-rbac-get-list/) | Vì sao RBAC chặn kubectl get pods khi Role đã có verb get? | 1.36.4 |
| [k8s-ready-endpoints](k8s-ready-endpoints/) | Readiness probe, EndpointSlice và kube-proxy: vì sao pod Running vẫn không nhận lưu lượng | 1.36.4 |
| [k8s-reconciliation-loop](k8s-reconciliation-loop/) | Reconciliation loop: vì sao pod bị xoá vẫn tự động khôi phục | 1.36.4 |
| [k8s-request-limit](k8s-request-limit/) | Scheduler xếp pod theo request, kernel cưỡng chế limit qua cgroup | 1.36.4 |
| [k8s-resource-quota](k8s-resource-quota/) | ResourceQuota và LimitRange: vì sao có ResourceQuota mà thiếu LimitRange thì pod mới bị từ chối | 1.36.4 |
| [k8s-rollout-undo](k8s-rollout-undo/) | Vì sao kubectl rollout undo cấp revision mới thay vì về số cũ? | 1.36.4 |
| [k8s-secret-base64](k8s-secret-base64/) | Secret chỉ là base64: ba cửa đọc giá trị ở API, etcd và trong pod | 1.36.4 |
| [k8s-service-endpoints](k8s-service-endpoints/) | Pod đổi IP liên tục: vì sao Service vẫn trỏ đúng | 1.36.4 |
| [k8s-statefulset-identity](k8s-statefulset-identity/) | Vì sao pod StatefulSet tạo lại đổi IP nhưng vẫn giữ PVC và tên DNS? | 1.36.4 |

Repo được sinh tự động từ nguồn bài; sửa ở đây sẽ bị ghi đè.
