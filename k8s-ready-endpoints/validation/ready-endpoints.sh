#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-ready-endpoints.
#
#   0  bốn phép đều đạt
#   1  chưa đủ 3 pod web ở phase Running — bài cần pod CHẠY rồi mới nói
#      được chuyện Running mà không nhận lưu lượng
#   2  EndpointSlice của Service web không có endpoint nào — selector không
#      khớp pod; đây là kiểu hỏng KHÁC kiểu bài dạy
#   3  có endpoint nhưng chưa đủ 3 endpoint ready=true — readiness probe hỏng,
#      đúng kiểu hỏng bài dạy (ở trạng thái cuối bài, probe phải đã được sửa)
#   4  đủ endpoint ready mà client vẫn không nhận HTTP 200 qua Service — lỗi
#      nằm sau EndpointSlice (vd. targetPort sai)
#   9  lỗi công cụ hoặc thiếu pod client
#
# Dùng: ready-endpoints.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — pod web phải CHẠY. Đọc phase, không đọc Ready: phép kiểm này tách
# "container không lên" khỏi "container lên mà chưa sẵn sàng".
deadline=$((SECONDS + WAIT)); running=0
while (( SECONDS < deadline )); do
    running=$(kubectl -n "$NS" get pods -l app=web --field-selector=status.phase=Running \
                -o name 2>/dev/null | wc -l | tr -d ' ')
    (( running >= 3 )) && break
    sleep 2
done
(( running >= 3 )) || bad "chỉ $running/3 pod web ở phase Running sau ${WAIT}s" 1
ok "$running pod web ở phase Running"

# 2 + 3 — đọc điều kiện ready của từng endpoint trong EndpointSlice. Chờ tới
# khi đủ 3 endpoint ready=true hoặc hết hạn, rồi mới phân loại: rỗng hoàn
# toàn (selector) khác với có mà chưa ready (readiness).
deadline=$((SECONDS + WAIT)); total=0; nready=0
while (( SECONDS < deadline )); do
    conds=$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
              -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' 2>/dev/null)
    total=$(grep -c . <<<"$conds")
    nready=$(grep -cx true <<<"$conds")
    (( nready >= 3 )) && break
    sleep 2
done
(( total > 0 )) || bad "EndpointSlice của web không có endpoint nào — selector không khớp pod" 2
ok "EndpointSlice của web có $total endpoint"
(( nready >= 3 )) || bad "chỉ $nready/$total endpoint ready=true sau ${WAIT}s — readiness probe chưa đạt" 3
ok "$nready endpoint ready=true"

# 4 — lưu lượng qua Service thật sự tới được pod. Cần pod client Ready.
deadline=$((SECONDS + WAIT)); cready=""
while (( SECONDS < deadline )); do
    cready=$(kubectl -n "$NS" get pod client \
               -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$cready" == "True" ]] && break
    sleep 2
done
[[ "$cready" == "True" ]] || bad "pod client không Ready (Ready=${cready:-không có})" 9

code=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    code=$(kubectl -n "$NS" exec client -- curl -s -m 3 -o /dev/null -w '%{http_code}' http://web 2>/dev/null)
    [[ "$code" == "200" ]] && break
    sleep 2
done
[[ "$code" == "200" ]] || bad "client gọi http://web nhận '${code:-không gì}', không phải 200" 4
ok "client gọi http://web nhận 200"

printf 'checks=%d\n' "$checks"
exit 0
