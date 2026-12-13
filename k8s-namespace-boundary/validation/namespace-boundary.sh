#!/usr/bin/env bash
# Năm phép kiểm cho bài k8s-namespace-boundary.
#
#   0  năm phép đều đạt
#   1  pod client không Ready — mọi phép sau cần exec vào nó
#   2  dòng `search` trong /etc/resolv.conf của client không mở đầu bằng
#      namespace của nó — mất cơ chế gắn tên ngắn với namespace
#   3  tên ngắn `api` không ra ClusterIP của Service `api` cùng namespace với
#      client — mất bằng chứng tên ngắn đi về namespace của người gọi
#   4  tên có namespace `api.team-b` không phân giải được
#   5  NetworkPolicy của team-b không chặn lưu lượng từ namespace khác
#   9  lỗi công cụ
#
# Dùng: namespace-boundary.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — client Ready. Đọc điều kiện Ready chứ không đọc phase: pod Running mà
# readiness hỏng vẫn là pod chưa dùng được.
deadline=$((SECONDS + WAIT)); ready=""
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get pod client \
              -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$ready" == "True" ]] && break
    sleep 2
done
[[ "$ready" == "True" ]] || bad "pod client không Ready sau ${WAIT}s (Ready=$ready)" 1
ok "pod client Ready"

# 2 — kubelet ghi namespace của pod làm phần tử ĐẦU TIÊN của dòng search.
# So chính xác phần tử đầu, không chỉ grep có chứa: thứ tự mới là thứ quyết
# định tên ngắn đi về namespace nào trước.
search=$(kubectl -n "$NS" exec client -- grep '^search' /etc/resolv.conf 2>/dev/null)
first=$(awk '{print $2}' <<<"$search")
[[ "$first" == "$NS.svc.cluster.local" ]] \
  || bad "search của client mở đầu bằng '$first', không phải '$NS.svc.cluster.local'" 2
ok "resolv.conf: search mở đầu bằng $NS.svc.cluster.local"

# 3 — tên ngắn `api` phải ra đúng ClusterIP của Service `api` CÙNG namespace
# với client. So địa chỉ chứ không chỉ "phân giải được": trên node mang search
# domain riêng (kubelet nối nó vào sau ba phần tử cluster.local), một tên
# ngắn không khớp trong cụm vẫn có thể ra một địa chỉ ngoài cụm — phân giải
# được mà sai đích. Cụm lab hiện không có search domain của node, nhưng phép
# kiểm không dựa vào điều đó.
#
# Hỏi riêng IPv4 (ahostsv4), không dùng `getent hosts`: Service ở đây chỉ có
# IPv4, `getent hosts` hỏi AAAA trước, và trên node có search domain riêng
# truy vấn AAAA có thể trượt ra một địa chỉ IPv6 ngoài cụm.
local_ip=$(kubectl -n "$NS" get svc api -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
short_ip=$(kubectl -n "$NS" exec client -- getent ahostsv4 api 2>/dev/null | awk '{print $1; exit}')
[[ -n "$local_ip" && "$short_ip" == "$local_ip" ]] \
  || bad "tên ngắn api ra '${short_ip:-không gì}', ClusterIP của api trong $NS là '${local_ip:-không có}'" 3
ok "tên ngắn api ra ClusterIP của Service api trong $NS"

# 4 — tên có namespace thì phải phân giải được: ranh giới là của tên ngắn,
# không phải của DNS.
kubectl -n "$NS" exec client -- getent hosts api.team-b.svc.cluster.local >/dev/null 2>&1 \
  || bad "api.team-b.svc.cluster.local không phân giải được từ $NS" 4
ok "api.team-b.svc.cluster.local phân giải được từ $NS"

# 5 — sau khi team-b có NetworkPolicy, lưu lượng từ namespace khác phải bị
# chặn. Thử vài lần: plugin mạng áp policy bất đồng bộ.
blocked=0
for _ in 1 2 3 4 5; do
    if ! kubectl -n "$NS" exec client -- curl -s -m 3 -o /dev/null http://api.team-b >/dev/null 2>&1; then
        blocked=1; break
    fi
    sleep 2
done
(( blocked == 1 )) || bad "client ở $NS vẫn gọi được api.team-b dù team-b có NetworkPolicy" 5
ok "lưu lượng từ $NS vào team-b bị chặn"

printf 'checks=%d\n' "$checks"
exit 0
