#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-reconciliation-loop.
#
# Phân biệt "không có controller" với "có controller mà không làm nổi việc" là
# cả điểm của bài: pod đang chạy không có nghĩa là có thứ gì giữ cho nó chạy.
#
#   0  bốn phép đều đạt
#   1  không có Deployment — pod không có ai đứng sau  → negative/bare-pods.yaml
#   2  có Deployment nhưng không đủ pod Ready          → negative/bad-image.yaml
#   3  chuỗi sở hữu Pod → ReplicaSet → Deployment đứt
#   9  lỗi công cụ
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=5            # bài scale lên 5 ở bước 7
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
# jsonpath ĐỨNG TRƯỚC, phần còn lại bung ra làm nhiều tham số.
# Chữ ký cũ nhận resource ở "$1" nên `jp 'pods -l app=web' ...` gói cả cụm thành
# MỘT argv, kubectl đi tìm một resource tên là "pods -l app=web", không thấy, trả
# rỗng. Lỗi im lặng vì stderr bị nuốt.
jp()  { local path=$1; shift; kubectl -n "$NS" get "$@" -o jsonpath="$path" 2>/dev/null; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — phải có thứ gì đó đứng sau các pod
kubectl -n "$NS" get deploy/web >/dev/null 2>&1 \
  || bad "không có Deployment 'web' — pod chạy được nhưng không ai giữ cho chúng chạy" 1
ok "Deployment web tồn tại"

# 2 — đủ pod Ready trong hạn chờ
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(jp '{.status.readyReplicas}' deploy/web); ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "chỉ $ready/$WANT pod Ready sau ${WAIT}s — controller có đó nhưng không làm nổi việc" 2
ok "$WANT pod Ready"

# 3 — pod phải khai chủ sở hữu là ReplicaSet, không phải mồ côi
owner=$(jp '{.items[0].metadata.ownerReferences[0].kind}' pods -l app=web)
[[ "$owner" == "ReplicaSet" ]] \
  || bad "pod có chủ sở hữu là '${owner:-<không có>}', phải là ReplicaSet" 3
ok "Pod thuộc về một ReplicaSet"

# 4 — và ReplicaSet phải thuộc về Deployment. Đứt mắt xích này thì rolling
#     update và cascade delete đều không hoạt động.
rsowner=$(jp '{.items[0].metadata.ownerReferences[0].kind}' rs -l app=web)
[[ "$rsowner" == "Deployment" ]] \
  || bad "ReplicaSet có chủ sở hữu là '${rsowner:-<không có>}', phải là Deployment" 3
ok "ReplicaSet thuộc về Deployment"

printf 'checks=%d\n' "$checks"
exit 0
