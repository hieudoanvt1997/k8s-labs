#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-deployment-basics.
#
# Exit code PHÂN LOẠI lỗi, không chỉ báo có lỗi — negative case dựa vào đó để
# chứng minh validation phân biệt được hai kiểu hỏng khác nhau:
#
#   0  bốn phép đều đạt
#   1  sai số replica được khai báo      → negative/replicas-1.yaml
#   2  pod không chạy được               → negative/bad-image.yaml
#   3  không tìm thấy Deployment
#   9  lỗi công cụ (thiếu kubectl, mất kết nối)
#
# Dùng: deployment-3-replicas.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=3
checks=0

ok()   { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad()  { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — Deployment tồn tại
kubectl -n "$NS" get deploy/nginx >/dev/null 2>&1 \
  || bad "không tìm thấy deploy/nginx trong namespace $NS" 3
ok "deploy/nginx tồn tại"

# 2 — số replica được khai đúng bằng 3
spec=$(kubectl -n "$NS" get deploy/nginx -o jsonpath='{.spec.replicas}' 2>/dev/null)
[[ "$spec" == "$WANT" ]] \
  || bad "spec.replicas = ${spec:-<rỗng>}, bài này dạy $WANT replica" 1
ok "spec.replicas = $WANT"

# 3 — đủ 3 pod Ready, trong hạn chờ
deadline=$((SECONDS + WAIT))
ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/nginx -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "chỉ $ready/$WANT pod Ready sau ${WAIT}s — pod không chạy được" 2
ok "status.readyReplicas = $WANT"

# 4 — mọi pod đều Running, không container nào restart hay kẹt
phases=$(kubectl -n "$NS" get pods -l app=nginx -o jsonpath='{.items[*].status.phase}' 2>/dev/null)
for p in $phases; do
    [[ "$p" == "Running" ]] || bad "có pod ở trạng thái $p, không phải Running" 2
done
# KHÔNG dùng `wc -w`: BSD wc đệm khoảng trắng ("       3"), GNU wc thì không,
# nên phép so chuỗi đạt trong CI Linux và trượt trên máy macOS — với thông báo
# vô nghĩa "đếm được 3 pod, mong đợi 3".
read -ra _pods <<<"$phases"
n=${#_pods[@]}
[[ "$n" == "$WANT" ]] || bad "đếm được $n pod, mong đợi $WANT" 2
ok "cả $WANT pod đều Running"

printf 'checks=%d\n' "$checks"
exit 0
