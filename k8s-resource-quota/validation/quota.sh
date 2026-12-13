#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-resource-quota.
#
#   0  bốn phép đều đạt
#   1  không có ResourceQuota           → namespace không có trần nào
#   2  không có LimitRange              → negative/no-limitrange.yaml
#   3  không pod nào chạy được          → negative/quota-too-small.yaml
#   4  pod chạy nhưng không có requests → LimitRange không điền mặc định
#   9  lỗi công cụ
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=2
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — có trần cho cả namespace
kubectl -n "$NS" get resourcequota team-quota >/dev/null 2>&1 \
  || bad "không có ResourceQuota 'team-quota' — namespace không có trần nào" 1
ok "ResourceQuota team-quota tồn tại"

# 2 — có mặc định cho container. Thiếu nó thì quota từ chối mọi manifest
#     không khai resources, và cả đội đột nhiên không deploy được.
kubectl -n "$NS" get limitrange team-defaults >/dev/null 2>&1 \
  || bad "không có LimitRange 'team-defaults' — quota sẽ chặn mọi pod không khai requests" 2
ok "LimitRange team-defaults tồn tại"

# 3 — đủ pod Ready trong hạn chờ
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "chỉ $ready/$WANT pod Ready sau ${WAIT}s — không pod nào chạy được" 3
ok "$WANT pod Ready"

# 4 — pod phải CÓ requests dù manifest không khai. Đây là bằng chứng
#     LimitRange thật sự điền vào, chứ không chỉ tồn tại.
# Cố ý nhìn pod 'solo' chứ không phải 'web': web được tạo TRƯỚC LimitRange nên
# giữ nguyên giá trị rỗng. Đó là bài học của bước 7, không phải lỗi.
req=$(kubectl -n "$NS" get pods -l app=solo \
        -o jsonpath='{.items[0].spec.containers[0].resources.requests.cpu}' 2>/dev/null)
[[ -n "$req" ]] \
  || bad "pod không có requests.cpu — LimitRange không điền mặc định" 4
ok "pod nhận requests.cpu=$req dù manifest không khai"

printf 'checks=%d\n' "$checks"
exit 0
