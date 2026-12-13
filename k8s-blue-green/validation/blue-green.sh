#!/usr/bin/env bash
# Phép kiểm cho bài k8s-blue-green, ở trạng thái cuối bài: Service web đã
# chuyển sang green, Deployment web-blue đã bị xoá.
#
#   0  mọi phép đều đạt
#   1  Deployment web-green chưa có đủ 2 pod Ready (chuyển selector sang một
#      bản chưa sẵn sàng)
#   2  EndpointSlice của Service web không có endpoint nào (selector không
#      khớp pod nào, vd. gõ sai giá trị version)
#   3  EndpointSlice có endpoint không thuộc web-green (selector còn chọn blue,
#      hoặc chỉ chọn app=web nên trộn cả hai bản)
#   4  pod client gọi http://web mà không nhận câu trả lời của green
#   9  lỗi công cụ
#
# Dùng: blue-green.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# 1 — bản green phải sẵn sàng trước khi nói gì về chuyện chuyển sang nó.
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(k get deploy/web-green -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    (( ready >= 2 )) && break
    sleep 2
done
(( ready >= 2 )) || bad "web-green chỉ có $ready/2 pod Ready sau ${WAIT}s" 1
ok "web-green có $ready pod Ready"

# 2 + 3 — đọc endpoint của Service web. Chờ tới khi đúng 2 endpoint, cả hai
# là pod web-green và ready=true, rồi mới phân loại: rỗng (selector không khớp)
# khác với có endpoint lạ (selector còn chọn blue hoặc trộn).
deadline=$((SECONDS + WAIT)); total=0; green=0; other=0
while (( SECONDS < deadline )); do
    eps=$(k get endpointslices -l kubernetes.io/service-name=web \
            -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' 2>/dev/null)
    total=$(grep -c . <<<"$eps")
    green=$(grep -c '^web-green-.* true$' <<<"$eps")
    other=$(grep -vc '^web-green-' <<<"$eps")
    [[ -z "$eps" ]] && other=0
    (( total == 2 && green == 2 )) && break
    sleep 2
done
(( total > 0 )) || bad "EndpointSlice của web không có endpoint nào — selector không khớp pod nào" 2
ok "EndpointSlice của web có $total endpoint"
(( other == 0 && green == 2 )) || bad "EndpointSlice của web có $other endpoint không thuộc web-green (green ready: $green)" 3
ok "cả $green endpoint là pod web-green, ready=true"

# 4 — lưu lượng qua Service thật sự tới green.
deadline=$((SECONDS + WAIT)); cready=""
while (( SECONDS < deadline )); do
    cready=$(k get pod client -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    [[ "$cready" == "True" ]] && break
    sleep 2
done
[[ "$cready" == "True" ]] || bad "pod client không Ready (Ready=${cready:-không có})" 9

body=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    body=$(k exec client -- curl -s -m 3 http://web 2>/dev/null)
    [[ "$body" == version=green* ]] && break
    sleep 2
done
[[ "$body" == version=green* ]] || bad "client gọi http://web nhận '${body:-không gì}', không phải green" 4
ok "client gọi http://web nhận '$body'"

printf 'checks=%d\n' "$checks"
exit 0
