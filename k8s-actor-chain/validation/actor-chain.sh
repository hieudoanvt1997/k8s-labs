#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-actor-chain.
#
# Exit code PHÂN LOẠI lỗi, không chỉ báo có lỗi:
#   0  bốn phép đều đạt
#   1  deployment chính không đạt 3 replica
#   2  không dựng được đúng hai kiểu hỏng mà bài cần
#   3  không tìm thấy deploy/web
#   9  lỗi công cụ
#
# Dùng: actor-chain.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — deployment chính tồn tại
kubectl -n "$NS" get deploy/web >/dev/null 2>&1 \
  || bad "không tìm thấy deploy/web trong namespace $NS" 3
ok "deploy/web tồn tại"

# 2 — đủ 3 pod Ready
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(kubectl -n "$NS" get deploy/web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
    ready=${ready:-0}
    [[ "$ready" == "3" ]] && break
    sleep 2
done
[[ "$ready" == "3" ]] || bad "chỉ $ready/3 pod Ready sau ${WAIT}s" 1
ok "status.readyReplicas = 3"

# 3 — pod hỏng-kéo-image phải KẸT Ở KUBELET, tức là ĐÃ ĐƯỢC GÁN NODE.
#
# Đây là điểm mấu chốt của cả bài. Nếu pod này không được gán node thì hai
# tình huống hỏng trở thành một, và bài mất luôn thứ nó định dạy. Kiểm
# nodeName chứ không kiểm trạng thái: trạng thái đi qua nhiều giá trị
# (Pending -> ErrImagePull -> ImagePullBackOff) còn nodeName thì dứt khoát.
deadline=$((SECONDS + WAIT)); node=""
while (( SECONDS < deadline )); do
    node=$(kubectl -n "$NS" get pod -l app=pull-fail \
             -o jsonpath='{.items[0].spec.nodeName}' 2>/dev/null)
    [[ -n "$node" ]] && break
    sleep 2
done
[[ -n "$node" ]] || bad "pod pull-fail chưa được gán node — không dựng được kiểu hỏng ở kubelet" 2
ok "pod pull-fail đã được gán node ($node), hỏng ở tầng kubelet"

# 4 — pod hỏng-xếp-node phải KHÔNG BAO GIỜ được gán node.
sleep 5
node2=$(kubectl -n "$NS" get pod -l app=sched-fail \
          -o jsonpath='{.items[0].spec.nodeName}' 2>/dev/null)
[[ -z "$node2" ]] \
  || bad "pod sched-fail lại được gán node ($node2) — cụm quá to, tăng CPU request" 2
ok "pod sched-fail không được gán node, hỏng ở tầng scheduler"

printf 'checks=%d\n' "$checks"
exit 0
