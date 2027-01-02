# k8s-labs

Lab chạy được của các bài Kubernetes trên blog: https://heyhieudvt.com/blog/category/kubernetes

Mỗi thư mục là một bài: manifest, script kiểm tra và README đi từ chuẩn bị cụm kind tới dọn dẹp.
Output trong bài viết lấy từ một lần chạy thật của đúng các file này.

| Thư mục | Bài | Kubernetes |
|---|---|---|
| [k8s-actor-chain](k8s-actor-chain/) | [Thành phần nào làm việc gì: khi hỏng thì đọc log ở đâu](https://heyhieudvt.com/blog/ai-lam-viec-gi-va-khi-hong-thi-doc-log-cua-ai) | 1.36.4 |
| [k8s-admission-path](k8s-admission-path/) | [ValidatingAdmissionPolicy cho pod: apply Deployment qua, pod bị chặn](https://heyhieudvt.com/blog/validatingadmissionpolicy-cho-pod-apply-deployment-qua-pod-bi-chan) | 1.36.4 |
| [k8s-api-deprecation](k8s-api-deprecation/) | [Kubernetes · Cấp 1 · Bài 30 · Thực hành: Version của API, storage version và nâng cấp manifest cũ](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-30-thuc-hanh-version-cua-api-storage-version-va-n) | 1.36.4 |
| [k8s-apiserver-etcd](k8s-apiserver-etcd/) | [Kubernetes · Cấp 2 · Bài 1 · Thực hành: Lưu object vào etcd, resourceVersion và lỗi Conflict](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-1-thuc-hanh-luu-object-vao-etcd-resourceversion-v) | 1.36.4 |
| [k8s-blue-green](k8s-blue-green/) | [Đổi selector của Service sang green: vì sao kết nối cũ vẫn tới blue?](https://heyhieudvt.com/blog/doi-selector-cua-service-sang-green-vi-sao-ket-noi-cu-van-toi-blue) | 1.36.4 |
| [k8s-canary](k8s-canary/) | [Tỉ lệ canary nằm ở EndpointSlice ready, không có trường nào ghi](https://heyhieudvt.com/blog/ti-le-canary-nam-o-endpointslice-ready-khong-co-truong-nao-ghi) | 1.36.4 |
| [k8s-cluster-architecture](k8s-cluster-architecture/) | [Kubernetes · Cấp 0 · Bài 2 · Thực hành: Các thành phần của một cụm Kubernetes](https://heyhieudvt.com/blog/control-plane-la-static-pod-con-kubelet-la-dich-vu-tren-node) | 1.36.4 |
| [k8s-clusterrole-binding](k8s-clusterrole-binding/) | [Kubernetes · Cấp 2 · Bài 5 · Thực hành: Role, ClusterRole và phạm vi của binding](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-5-thuc-hanh-role-clusterrole-va-pham-vi-cua-bindi) | 1.36.4 |
| [k8s-configmap-reload](k8s-configmap-reload/) | [Sửa ConfigMap không làm Deployment rollout, kubelet chỉ thay file](https://heyhieudvt.com/blog/sua-configmap-khong-lam-deployment-rollout-kubelet-chi-thay-file) | 1.36.4 |
| [k8s-cronjob](k8s-cronjob/) | [Kubernetes · Cấp 1 · Bài 3 · Thực hành: CronJob khi lần chạy trước chưa xong và khi lỡ lịch](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-3-thuc-hanh-cronjob-khi-lan-chay-truoc-chua-xong) | 1.36.4 |
| [k8s-daemonset-placement](k8s-daemonset-placement/) | [Kubernetes · Cấp 1 · Bài 4 · Thực hành: DaemonSet và cơ chế phân bổ pod lên từng node](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-4-thuc-hanh-daemonset-va-co-che-phan-bo-pod-len-t) | 1.36.4 |
| [k8s-data-lifetime](k8s-data-lifetime/) | [emptyDir, PVC và filesystem container: dữ liệu mất khi nào?](https://heyhieudvt.com/blog/emptydir-pvc-va-filesystem-container-du-lieu-mat-khi-nao) | 1.36.4 |
| [k8s-deployment-basics](k8s-deployment-basics/) | [kubectl apply trả về rồi, nhưng chưa có gì chạy](https://heyhieudvt.com/blog/kubectl-apply-tra-ve-roi-nhung-chua-co-gi-chay) | 1.36.4 |
| [k8s-env-vs-volume](k8s-env-vs-volume/) | [Vì sao sửa ConfigMap chỉ cập nhật volume mà bỏ qua env và subPath?](https://heyhieudvt.com/blog/vi-sao-sua-configmap-chi-cap-nhat-volume-ma-bo-qua-env-va-subpath) | 1.36.4 |
| [k8s-first-pod](k8s-first-pod/) | [Kubernetes · Cấp 0 · Bài 5 · Thực hành: Thao tác với pod bằng kubectl logs, exec và delete](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-5-thuc-hanh-thao-tac-voi-pod-bang-kubectl-logs-ex) | 1.36.4 |
| [k8s-graceful-shutdown](k8s-graceful-shutdown/) | [Rollout rơi request vì tín hiệu dừng không chờ kube-proxy gỡ luật](https://heyhieudvt.com/blog/rollout-roi-request-vi-tin-hieu-dung-khong-cho-kube-proxy-go-luat) | 1.36.4 |
| [k8s-helm-basics](k8s-helm-basics/) | [Kubernetes · Cấp 1 · Bài 28 · Thực hành: Cài đặt, nâng cấp và rollback ứng dụng bằng Helm](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-28-thuc-hanh-cai-dat-nang-cap-va-rollback-ung-dun) | 1.36.4 |
| [k8s-ingress-controller](k8s-ingress-controller/) | [Ingress chỉ là dữ liệu cho tới khi controller dựng luật định tuyến](https://heyhieudvt.com/blog/ingress-chi-la-du-lieu-cho-toi-khi-controller-dung-luat-dinh-tuyen) | 1.36.4 |
| [k8s-init-containers](k8s-init-containers/) | [Kubernetes · Cấp 1 · Bài 5 · Thực hành: Init container và cách đọc lỗi khi pod chưa khởi động](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-5-thuc-hanh-init-container-va-cach-doc-loi-khi-po) | 1.36.4 |
| [k8s-job-backofflimit](k8s-job-backofflimit/) | [Vì sao Job OnFailure chạm backoffLimit lại không còn pod?](https://heyhieudvt.com/blog/vi-sao-job-onfailure-cham-backofflimit-lai-khong-con-pod) | 1.36.4 |
| [k8s-kind-cluster](k8s-kind-cluster/) | [Kubernetes · Cấp 0 · Bài 3 · Thực hành: Dựng cụm bằng kind và quản lý context trong kubeconfig](https://heyhieudvt.com/blog/kubectl-chon-cum-va-danh-tinh-qua-current-context-trong-kubeconfig) | 1.36.4 |
| [k8s-kubectl-debug](k8s-kubectl-debug/) | [Kubernetes · Cấp 1 · Bài 21 · Thực hành: Gỡ lỗi container không có shell bằng kubectl debug](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-21-thuc-hanh-go-loi-container-khong-co-shell-bang) | 1.36.4 |
| [k8s-kubectl-yaml](k8s-kubectl-yaml/) | [Kubernetes · Cấp 0 · Bài 4 · Thực hành: Quản lý object với kubectl create, apply, edit và explain](https://heyhieudvt.com/blog/kubernetes-cap-0-bai-4-thuc-hanh-quan-ly-object-voi-kubectl-create-app) | 1.36.4 |
| [k8s-kubelet-cri](k8s-kubelet-cri/) | [Kubernetes · Cấp 2 · Bài 3 · Thực hành: Kubelet, CRI và containerd khi dựng và gỡ lỗi pod](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-3-thuc-hanh-kubelet-cri-va-containerd-khi-dung-va) | 1.36.4 |
| [k8s-kustomize-overlays](k8s-kustomize-overlays/) | [Kubernetes · Cấp 1 · Bài 29 · Thực hành: Quản lý manifest nhiều môi trường bằng Kustomize](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-29-thuc-hanh-quan-ly-manifest-nhieu-moi-truong-ba) | 1.36.4 |
| [k8s-labels-selectors](k8s-labels-selectors/) | [Đổi một nhãn và pod rời khỏi controller đang quản nó](https://heyhieudvt.com/blog/doi-mot-nhan-va-pod-roi-khoi-controller-dang-quan-no) | 1.36.4 |
| [k8s-limitrange](k8s-limitrange/) | [Kubernetes · Cấp 1 · Bài 11 · Thực hành: Đặt requests và limits mặc định cho pod bằng LimitRange](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-11-thuc-hanh-dat-requests-va-limits-mac-dinh-cho) | 1.36.4 |
| [k8s-logs-previous](k8s-logs-previous/) | [kubectl logs --previous chỉ lùi một lần chạy vì kubelet xoá log cũ](https://heyhieudvt.com/blog/kubectl-logs-previous-chi-lui-mot-lan-chay-vi-kubelet-xoa-log-cu) | 1.36.4 |
| [k8s-namespace-boundary](k8s-namespace-boundary/) | [Namespace là phạm vi tên, không phải ranh giới mạng](https://heyhieudvt.com/blog/namespace-la-pham-vi-ten-khong-phai-ranh-gioi-mang) | 1.36.4 |
| [k8s-networkpolicy-basics](k8s-networkpolicy-basics/) | [Kubernetes · Cấp 1 · Bài 16 · Thực hành: Giới hạn kết nối vào pod bằng NetworkPolicy](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-16-thuc-hanh-gioi-han-ket-noi-vao-pod-bang-networ) | 1.36.4 |
| [k8s-node-affinity](k8s-node-affinity/) | [Kubernetes · Cấp 2 · Bài 6 · Thực hành: Cách chọn node cho pod bằng nodeSelector và nodeAffinity](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-6-thuc-hanh-cach-chon-node-cho-pod-bang-nodeselec) | 1.36.4 |
| [k8s-pod-security-baseline](k8s-pod-security-baseline/) | [Pod Security Admission: cưỡng chế bốn thiết lập bảo mật tại tầng API server](https://heyhieudvt.com/blog/pod-security-admission-cuong-che-bon-thiet-lap-bao-mat-tai-tang-api-server) | 1.36.4 |
| [k8s-pod-troubleshooting](k8s-pod-troubleshooting/) | [Kubernetes · Cấp 1 · Bài 20 · Thực hành: Chẩn đoán pod không chạy qua event và trạng thái](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-20-thuc-hanh-chan-doan-pod-khong-chay-qua-event-v) | 1.36.4 |
| [k8s-probes](k8s-probes/) | [Liveness probe hỏng: kubelet khởi động lại container trong cùng pod](https://heyhieudvt.com/blog/liveness-probe-hong-kubelet-khoi-dong-lai-container-trong-cung-pod) | 1.36.4 |
| [k8s-projected-volumes](k8s-projected-volumes/) | [Kubernetes · Cấp 1 · Bài 25 · Thực hành: emptyDir, downwardAPI và projected volume của pod](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-25-thuc-hanh-emptydir-downwardapi-va-projected-vo) | 1.36.4 |
| [k8s-pvc-binding](k8s-pvc-binding/) | [Pod Pending vì PVC: lỗi StorageClass chỉ hiện trong event của PVC](https://heyhieudvt.com/blog/pod-pending-vi-pvc-loi-storageclass-chi-hien-trong-event-cua-pvc) | 1.36.4 |
| [k8s-qos-eviction](k8s-qos-eviction/) | [Node thiếu RAM: kubelet evict theo mức vượt request, không theo QoS](https://heyhieudvt.com/blog/node-thieu-ram-kubelet-evict-theo-muc-vuot-request-khong-theo-qos) | 1.36.4 |
| [k8s-rbac-get-list](k8s-rbac-get-list/) | [Vì sao RBAC chặn kubectl get pods khi Role đã có verb get?](https://heyhieudvt.com/blog/vi-sao-rbac-chan-kubectl-get-pods-khi-role-da-co-verb-get) | 1.36.4 |
| [k8s-ready-endpoints](k8s-ready-endpoints/) | [Readiness probe, EndpointSlice và kube-proxy: vì sao pod Running vẫn không nhận lưu lượng](https://heyhieudvt.com/blog/readiness-probe-endpointslice-va-kube-proxy-vi-sao-pod-running-van-kho) | 1.36.4 |
| [k8s-reconciliation-loop](k8s-reconciliation-loop/) | [Reconciliation loop: vì sao pod bị xoá vẫn tự động khôi phục](https://heyhieudvt.com/blog/reconciliation-loop-vi-sao-pod-bi-xoa-van-tu-dong-khoi-phuc) | 1.36.4 |
| [k8s-request-limit](k8s-request-limit/) | [Scheduler xếp pod theo request, kernel cưỡng chế limit qua cgroup](https://heyhieudvt.com/blog/scheduler-xep-pod-theo-request-kernel-cuong-che-limit-qua-cgroup) | 1.36.4 |
| [k8s-resource-quota](k8s-resource-quota/) | [ResourceQuota và LimitRange: vì sao có ResourceQuota mà thiếu LimitRange thì pod mới bị từ chối](https://heyhieudvt.com/blog/resourcequota-va-limitrange-vi-sao-quota-thieu-limitrange-se-chan-moi-tien-trinh-deploy) | 1.36.4 |
| [k8s-rollout-undo](k8s-rollout-undo/) | [Vì sao kubectl rollout undo cấp revision mới thay vì về số cũ?](https://heyhieudvt.com/blog/vi-sao-kubectl-rollout-undo-cap-revision-moi-thay-vi-ve-so-cu) | 1.36.4 |
| [k8s-scheduler-filter-score](k8s-scheduler-filter-score/) | [Kubernetes · Cấp 2 · Bài 2 · Thực hành: Cách scheduler chọn node và đọc lý do pod Pending](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-2-thuc-hanh-cach-scheduler-chon-node-va-doc-ly-do) | 1.36.4 |
| [k8s-secret-base64](k8s-secret-base64/) | [Secret chỉ là base64: ba cửa đọc giá trị ở API, etcd và trong pod](https://heyhieudvt.com/blog/secret-chi-la-base64-ba-cua-doc-gia-tri-o-api-etcd-va-trong-pod) | 1.36.4 |
| [k8s-securitycontext](k8s-securitycontext/) | [Kubernetes · Cấp 1 · Bài 34 · Thực hành: Giới hạn quyền container bằng SecurityContext](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-34-thuc-hanh-gioi-han-quyen-container-bang-securi) | 1.36.4 |
| [k8s-service-endpoints](k8s-service-endpoints/) | [Pod đổi IP liên tục: vì sao Service vẫn trỏ đúng](https://heyhieudvt.com/blog/pod-doi-ip-lien-tuc-vi-sao-service-van-tro-dung) | 1.36.4 |
| [k8s-service-types](k8s-service-types/) | [Kubernetes · Cấp 1 · Bài 14 · Thực hành: Ba kiểu Service ClusterIP, NodePort và LoadBalancer](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-14-thuc-hanh-ba-kieu-service-clusterip-nodeport-v) | 1.36.4 |
| [k8s-serviceaccount](k8s-serviceaccount/) | [Kubernetes · Cấp 1 · Bài 33 · Thực hành: ServiceAccount và token của pod khi gọi API server](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-33-thuc-hanh-serviceaccount-va-token-cua-pod-khi) | 1.36.4 |
| [k8s-sidecar](k8s-sidecar/) | [Kubernetes · Cấp 1 · Bài 6 · Thực hành: Sidecar container và vòng đời của pod trong Job](https://heyhieudvt.com/blog/kubernetes-cap-1-bai-6-thuc-hanh-sidecar-container-va-vong-doi-cua-pod) | 1.36.4 |
| [k8s-statefulset-identity](k8s-statefulset-identity/) | [Vì sao pod StatefulSet tạo lại đổi IP nhưng vẫn giữ PVC và tên DNS?](https://heyhieudvt.com/blog/vi-sao-pod-statefulset-tao-lai-doi-ip-nhung-van-giu-pvc-va-ten-dns) | 1.36.4 |
| [k8s-static-pods](k8s-static-pods/) | [Kubernetes · Cấp 2 · Bài 4 · Thực hành: Static pod và mirror pod của kubelet](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-4-thuc-hanh-static-pod-va-mirror-pod-cua-kubelet) | 1.36.4 |
| [k8s-taints-tolerations](k8s-taints-tolerations/) | [Kubernetes · Cấp 2 · Bài 7 · Thực hành: Kiểm soát pod vào và ở lại node bằng taint và toleration](https://heyhieudvt.com/blog/kubernetes-cap-2-bai-7-thuc-hanh-taint-va-toleration-de-chan-va-duoi-p) | 1.36.4 |
| [k8s-why-orchestration](k8s-why-orchestration/) | [Kubernetes · Cấp 0 · Bài 1 · Thực hành: Kubernetes giải quyết vấn đề gì so với Docker](https://heyhieudvt.com/blog/kubelet-chay-lai-container-chet-node-tat-chi-deployment-co-pod-moi) | 1.36.4 |

Repo được sinh tự động từ nguồn bài; sửa ở đây sẽ bị ghi đè.
