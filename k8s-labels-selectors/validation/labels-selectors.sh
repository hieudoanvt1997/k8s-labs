#!/usr/bin/env bash
# Bốn phép kiểm cho bài k8s-labels-selectors.
#
#   0  bốn phép đều đạt
#   1  hai Deployment không đạt đúng 2 và 3 replica
#   2  không dựng được tình huống bài cần (pod lẻ loi, hoặc selector RS)
#   3  không tìm thấy deploy/web-a
#   9  lỗi công cụ
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl -n "$NS" version --request-timeout=10s >/dev/null 2>&1 \
  || kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

kubectl -n "$NS" get deploy/web-a >/dev/null 2>&1 \
  || bad "không tìm thấy deploy/web-a trong namespace $NS" 3
ok "deploy/web-a tồn tại"

for pair in web-a:2 web-b:3; do
    name=${pair%%:*}; want=${pair##*:}
    deadline=$((SECONDS + WAIT)); r=0
    while (( SECONDS < deadline )); do
        r=$(kubectl -n "$NS" get deploy/"$name" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
        r=${r:-0}; [[ "$r" == "$want" ]] && break; sleep 2
    done
    [[ "$r" == "$want" ]] || bad "$name có $r/$want pod Ready sau ${WAIT}s" 1
done
ok "web-a = 2 và web-b = 3 pod Ready"

# Mấu chốt 1: selector của ReplicaSet phải RỘNG HƠN selector của Deployment.
#
# Cả bài dựa vào việc Deployment tự thêm pod-template-hash vào selector của
# ReplicaSet. Nếu phiên bản Kubernetes nào đó bỏ hành vi này thì lập luận
# "pod lẻ loi không bị nhận nuôi" sụp, mà mọi thứ khác vẫn xanh.
rs_sel=$(kubectl -n "$NS" get rs -l app=web \
           -o jsonpath='{.items[0].spec.selector.matchLabels}' 2>/dev/null)
case "$rs_sel" in
    *pod-template-hash*) ok "selector của ReplicaSet có pod-template-hash" ;;
    *) bad "selector RS không có pod-template-hash (='$rs_sel') — bài mất lập luận chính" 2 ;;
esac

# Mấu chốt 2: pod lẻ loi phải TỒN TẠI và KHÔNG có chủ.
deadline=$((SECONDS + WAIT)); owner="chưa-đọc"
while (( SECONDS < deadline )); do
    kubectl -n "$NS" get pod le-loi >/dev/null 2>&1 || { sleep 2; continue; }
    owner=$(kubectl -n "$NS" get pod le-loi \
              -o jsonpath='{.metadata.ownerReferences[0].name}' 2>/dev/null)
    break
done
kubectl -n "$NS" get pod le-loi >/dev/null 2>&1 \
  || bad "không có pod le-loi — không dựng được tình huống pod mồ côi" 2
[[ -z "$owner" ]] \
  || bad "pod le-loi lại có chủ ($owner) — hành vi nhận nuôi khác giả định của bài" 2
ok "pod le-loi tồn tại và không thuộc controller nào"

printf 'checks=%d\n' "$checks"
exit 0
