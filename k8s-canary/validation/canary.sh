#!/usr/bin/env bash
# Phép kiểm cho bài k8s-canary, ở trạng thái cuối bài: web-stable 9 pod,
# web-canary 1 pod, Service web chọn theo app=web, canary nhận 1/10 số kết
# nối mới.
#
#   0  mọi phép đều đạt
#   1  Service web không có, hoặc selector của nó có khoá track (chỉ chọn một
#      bản, canary nhận 0% hoặc 100%)
#   2  không có endpoint canary nào ready=true (pod canary chưa Ready hoặc
#      không khớp selector)
#   3  số endpoint canary ready nhân 10 khác tổng số endpoint ready: canary
#      không còn nhận 1/10 số kết nối mới
#   4  kube-proxy chưa viết đúng một nhánh luật cho mỗi endpoint ready
#   9  lỗi công cụ
#
# Dùng: canary.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# Đếm endpoint ready=true của Service web theo Deployment (tiền tố tên pod).
ready_eps() {
    k get endpointslices -l kubernetes.io/service-name=web \
        -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}' 2>/dev/null \
        | grep ' true$'
}

# 1 — Service phải chọn cả hai bản: selector chỉ có nhãn chung.
sel=$(k get service web -o jsonpath='{.spec.selector}' 2>/dev/null) \
    || bad "không có Service web" 1
track=$(k get service web -o jsonpath='{.spec.selector.track}' 2>/dev/null)
[[ -z "$track" ]] || bad "selector của Service web có track=$track ($sel): chỉ chọn một bản" 1
ok "selector của Service web: $sel"

# 2 — canary phải có ít nhất một endpoint ready.
deadline=$((SECONDS + WAIT)); canary=0
while (( SECONDS < deadline )); do
    canary=$(ready_eps | grep -c '^web-canary-')
    (( canary >= 1 )) && break
    sleep 2
done
(( canary >= 1 )) || bad "không có endpoint web-canary nào ready=true sau ${WAIT}s" 2
ok "web-canary có $canary endpoint ready"

# 3 — tỉ lệ. Chờ tới khi số endpoint ready bằng tổng replicas khai trong hai
# Deployment (rollout xong, pod thừa đã ra khỏi slice), rồi mới so.
want=0; total=0
deadline=$((SECONDS + WAIT))
while (( SECONDS < deadline )); do
    want=$(k get deployments -l app=web -o jsonpath='{range .items[*]}{.spec.replicas}{"\n"}{end}' 2>/dev/null \
            | awk '{s+=$1} END {print s+0}')
    eps=$(ready_eps)
    total=$(grep -c . <<<"$eps")
    canary=$(grep -c '^web-canary-' <<<"$eps")
    (( want > 0 && total == want )) && break
    sleep 2
done
(( canary * 10 == total )) \
    || bad "canary có $canary/$total endpoint ready: nhận 1/$(( total / (canary > 0 ? canary : 1) )) chứ không phải 1/10" 3
ok "canary có $canary/$total endpoint ready (1/10)"

# 4 — kube-proxy: mỗi endpoint ready một nhánh trong chain KUBE-SVC của Service.
kubectl -n kube-system rollout status ds/kube-proxy --timeout=60s >/dev/null 2>&1 \
    || bad "kube-proxy chưa sẵn sàng" 9
deadline=$((SECONDS + WAIT)); rules=0
while (( SECONDS < deadline )); do
    rules=$(kubectl exec -n kube-system ds/kube-proxy -- iptables-save -t nat 2>/dev/null \
            | grep -cE -- "^-A KUBE-SVC-.*\"$NS/web -> .* -j KUBE-SEP-")
    (( rules == total )) && break
    sleep 2
done
(( rules == total )) || bad "chain KUBE-SVC của web có $rules nhánh, EndpointSlice có $total endpoint ready" 4
ok "kube-proxy viết $rules nhánh cho $total endpoint ready"

printf 'checks=%d\n' "$checks"
exit 0
