#!/usr/bin/env bash
# Phép kiểm cho bài k8s-statefulset-identity, ở trạng thái cuối bài: StatefulSet
# web 2 bản, Service web headless, pod web-0 dùng PVC data-web-0, và tên
# web-0.web phân giải ra đúng IP hiện tại của pod web-0.
#
#   0  mọi phép đều đạt
#   1  StatefulSet web không đủ 2 bản Ready
#   2  pod web-0 không dùng PVC data-web-0, hoặc PVC đó chưa Bound: dữ liệu
#      không đi theo tên pod
#   3  không có Service web, hoặc Service web không headless (có ClusterIP)
#   4  từ pod client, tên web-0.web không phân giải ra IP của pod web-0
#   9  lỗi công cụ
#
# Dùng: statefulset-identity.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-120}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# 3 — Service web phải tồn tại và headless. Kiểm thẳng trường clusterIP chứ
# không suy từ DNS: CoreDNS có nhánh trả lời tên <pod>.<service> cả với Service
# thường, nên DNS chạy được chưa chứng minh Service đúng loại.
cip=$(k get service web -o jsonpath='{.spec.clusterIP}' 2>/dev/null) \
    || bad "không có Service web" 3
[[ "$cip" == "None" ]] || bad "Service web không headless (clusterIP=$cip)" 3
ok "Service web headless (clusterIP=None)"

# 2 — pod web-0 phải dùng PVC data-web-0 và PVC đó Bound.
deadline=$((SECONDS + WAIT)); claim=""; found=0
while (( SECONDS < deadline )); do
    if k get pod web-0 >/dev/null 2>&1; then
        found=1
        claim=$(k get pod web-0 -o jsonpath='{.spec.volumes[?(@.name=="data")].persistentVolumeClaim.claimName}' 2>/dev/null)
        break
    fi
    sleep 2
done
(( found )) || bad "không có pod web-0 sau ${WAIT}s" 1
[[ "$claim" == "data-web-0" ]] || bad "volume data của web-0 không phải PVC data-web-0 (claim='$claim')" 2
phase=""
while (( SECONDS < deadline )); do
    phase=$(k get pvc data-web-0 -o jsonpath='{.status.phase}' 2>/dev/null)
    [[ "$phase" == "Bound" ]] && break
    sleep 2
done
[[ "$phase" == "Bound" ]] || bad "PVC data-web-0 chưa Bound (phase='$phase')" 2
ok "web-0 dùng PVC data-web-0, Bound"

# 1 — StatefulSet đủ 2 bản Ready.
ready=0
while (( SECONDS < deadline )); do
    ready=$(k get statefulset web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "2" ]] && break
    sleep 2
done
[[ "$ready" == "2" ]] || bad "StatefulSet web chỉ có $ready/2 bản Ready" 1
ok "StatefulSet web 2/2 Ready"

# 4 — tên web-0.web phải phân giải ra đúng IP hiện tại của pod web-0. Lặp vì
# CoreDNS có thể còn giữ câu trả lời phủ định trong bộ nhớ đệm tới 30 giây.
deadline=$((SECONDS + WAIT)); dns=""; ip=""
while (( SECONDS < deadline )); do
    ip=$(k get pod web-0 -o jsonpath='{.status.podIP}' 2>/dev/null)
    dns=$(k exec client -- getent ahostsv4 web-0.web 2>/dev/null | awk 'NR==1 {print $1}')
    [[ -n "$ip" && "$dns" == "$ip" ]] && break
    sleep 2
done
[[ -n "$ip" && "$dns" == "$ip" ]] || bad "web-0.web phân giải ra '$dns', IP của web-0 là '$ip'" 4
ok "web-0.web phân giải ra IP của pod web-0"

printf 'checks=%d\n' "$checks"
exit 0
