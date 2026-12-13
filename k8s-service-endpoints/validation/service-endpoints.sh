#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-service-endpoints.
#
#   0  bốn phép đều đạt
#   1  deployment không đạt 3 replica
#   2  EndpointSlice không khớp IP của pod — bài mất thứ nó định dạy
#   3  không tìm thấy service/web
#   9  lỗi công cụ
#
# Dùng: service-endpoints.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

kubectl -n "$NS" get svc/web >/dev/null 2>&1 \
  || bad "không tìm thấy service/web trong namespace $NS" 3
ok "service/web tồn tại"

deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "3" ]] && break
    sleep 2
done
[[ "$ready" == "3" ]] || bad "chỉ $ready/3 pod Ready sau ${WAIT}s" 1
ok "status.readyReplicas = 3"

# Service phải có ClusterIP thật. "None" là headless — bài này không dạy loại đó,
# và nếu cụm mặc định ra headless thì mọi lập luận về địa chỉ bền đều sai.
cip=$(kubectl -n "$NS" get svc/web -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
[[ -n "$cip" && "$cip" != "None" ]] || bad "service/web không có ClusterIP (='$cip')" 3
ok "service/web có ClusterIP $cip"

# Phép kiểm mấu chốt: tập IP trong EndpointSlice phải TRÙNG KHỚP tập IP của pod.
#
# Kiểm bằng so tập hợp chứ không đếm số lượng. Đếm đúng 3 mà lệch IP thì bài
# vẫn "xanh" trong khi thứ nó định chứng minh — danh sách được giữ đúng tự
# động — lại sai.
deadline=$((SECONDS + WAIT))
while (( SECONDS < deadline )); do
    pod_ips=$(kubectl -n "$NS" get pods -l app=web \
                -o jsonpath='{.items[*].status.podIP}' 2>/dev/null | tr ' ' '\n' | sort -u)
    ep_ips=$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
               -o jsonpath='{.items[*].endpoints[*].addresses[*]}' 2>/dev/null | tr ' ' '\n' | sort -u)
    [[ -n "$pod_ips" && "$pod_ips" == "$ep_ips" ]] && break
    sleep 2
done
if [[ -z "$pod_ips" || "$pod_ips" != "$ep_ips" ]]; then
    printf '  pod : %s\n' "$(tr '\n' ' ' <<<"$pod_ips")" >&2
    printf '  slice: %s\n' "$(tr '\n' ' ' <<<"$ep_ips")" >&2
    bad "EndpointSlice không khớp IP của pod" 2
fi
ok "EndpointSlice khớp đúng $(wc -l <<<"$pod_ips" | tr -d ' ') IP của pod"

printf 'checks=%d\n' "$checks"
exit 0
