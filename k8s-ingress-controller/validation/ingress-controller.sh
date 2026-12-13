#!/usr/bin/env bash
# Ba phép kiểm cho bài k8s-ingress-controller.
#
#   0  ba phép đều đạt
#   1  Deployment `web` không Available — chưa có pod nào để Ingress dẫn tới
#   2  Ingress `web` không được controller nào nhận: class của nó không trỏ vào
#      IngressClass có spec.controller=traefik.io/ingress-controller, hoặc
#      status.loadBalancer vẫn trống sau thời gian chờ
#   3  Ingress đã được nhận nhưng request mang Host của nó không tới pod `web`
#      của chính namespace này (backend sai tên/cổng, luật không được dựng)
#   9  lỗi công cụ hoặc thiếu controller (ingress/traefik)
#
# Dùng: ingress-controller.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
CONTROLLER=traefik.io/ingress-controller
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9
kubectl -n ingress get deploy traefik >/dev/null 2>&1 || bad "không có Deployment ingress/traefik" 9

# 1 — web Available. Đọc điều kiện của Deployment, không đọc phase của pod:
# pod Running mà readiness hỏng thì Deployment vẫn chưa Available.
kubectl -n "$NS" wait --for=condition=Available deploy/web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment web trong $NS không Available sau ${WAIT}s" 1
ok "Deployment web Available"

# 2 — có controller nhận Ingress `web` không. Hai bằng chứng độc lập:
#   a) class khai trong Ingress phải là tên một IngressClass mang đúng
#      spec.controller của Traefik (chuỗi Traefik so khớp, không phải tên class)
#   b) status.loadBalancer có địa chỉ: Traefik chỉ ghi status cho Ingress nó nhận
cls=$(kubectl -n "$NS" get ingress web -o jsonpath='{.spec.ingressClassName}' 2>/dev/null) \
  || bad "không có Ingress web trong $NS" 2
ctl=""
[[ -n "$cls" ]] && ctl=$(kubectl get ingressclass "$cls" -o jsonpath='{.spec.controller}' 2>/dev/null)
[[ "$ctl" == "$CONTROLLER" ]] \
  || bad "Ingress web khai class '${cls:-trống}', IngressClass đó có controller '${ctl:-không tồn tại}', không phải $CONTROLLER" 2

deadline=$((SECONDS + WAIT)); addr=""
while (( SECONDS < deadline )); do
    addr=$(kubectl -n "$NS" get ingress web -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)
    [[ -n "$addr" ]] && break
    sleep 2
done
[[ -n "$addr" ]] || bad "status.loadBalancer của Ingress web vẫn trống sau ${WAIT}s: controller chưa nhận" 2
ok "Ingress web được controller $CONTROLLER nhận (status có địa chỉ)"

# 3 — request mang Host của Ingress phải tới pod web CỦA NAMESPACE NÀY. So nội
# dung trả lời chứ không chỉ mã 200: Ingress ở namespace khác có thể cùng host.
# Gọi từ trong pod controller để không phụ thuộc pod nào của bài.
host=$(kubectl -n "$NS" get ingress web -o jsonpath='{.spec.rules[0].host}' 2>/dev/null)
deadline=$((SECONDS + WAIT)); body=""
while (( SECONDS < deadline )); do
    body=$(kubectl -n ingress exec deploy/traefik -- \
             wget -qO- -T 3 --header "Host: $host" http://127.0.0.1:8000/ 2>/dev/null)
    [[ "$body" == *"namespace=$NS"* ]] && break
    sleep 2
done
[[ "$body" == *"namespace=$NS"* ]] \
  || bad "Host: $host qua Traefik không tới web trong $NS (trả lời: '${body:-không có}')" 3
ok "Host: $host qua Traefik tới pod web trong $NS"

printf 'checks=%d\n' "$checks"
exit 0
