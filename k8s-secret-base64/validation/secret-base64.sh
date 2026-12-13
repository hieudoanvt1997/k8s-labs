#!/usr/bin/env bash
# Phép kiểm cho bài k8s-secret-base64.
#
#   0  mọi phép đều đạt
#   1  Secret db-pass không có, hoặc data.password giải mã base64 không ra s3cr3t-db
#   2  người dùng dev đọc thẳng được Secret qua API (get hoặc list secrets)
#   3  người dùng dev không tạo được pod hoặc không đọc được log pod,
#      tức bài không còn dựng được đường đọc Secret qua pod
#   9  lỗi công cụ
#
# Phép kiểm quyền hỏi API server bằng impersonation (--as): RBAC authorizer trả
# lời đúng như khi chính dev gửi request.
#
# Dùng: secret-base64.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
command -v base64 >/dev/null || bad "không có base64 trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# `auth can-i` thoát 0 khi yes, 1 khi no; mã khác là lỗi công cụ.
can() {
    local out rc
    out=$(kubectl -n "$NS" auth can-i "$@" 2>&1); rc=$?
    if (( rc > 1 )); then bad "auth can-i $* lỗi: $out" 9; fi
    return "$rc"
}

# RBAC authorizer đọc Role/RoleBinding qua informer: vừa apply xong có thể trễ
# một nhịp. Phép "phải được phép" thử lại tới hạn chờ; phép "phải bị từ chối"
# chạy sau, lúc cache đã có Role (cùng một Role với các phép trước).
WAIT=${2:-20}; (( WAIT > 20 )) && WAIT=20
eventually() {
    local deadline=$((SECONDS + WAIT))
    while :; do
        "$@" && return 0
        (( SECONDS >= deadline )) && return 1
        sleep 1
    done
}

b64=$(kubectl -n "$NS" get secret db-pass -o jsonpath='{.data.password}' 2>/dev/null) \
    || bad "không đọc được Secret db-pass" 1
[[ -n "$b64" ]] || bad "Secret db-pass không có khoá password" 1
val=$(printf '%s' "$b64" | base64 -d 2>/dev/null) || bad "data.password không phải base64 hợp lệ" 1
[[ "$val" == "s3cr3t-db" ]] || bad "data.password giải mã ra '$val', không phải s3cr3t-db" 1
ok "data.password của db-pass giải mã base64 ra s3cr3t-db, không cần khoá"

eventually can create pods --as=dev || bad "dev không tạo được pod" 3
ok "dev tạo được pod"
eventually can get pods/log --as=dev || bad "dev không đọc được log pod" 3
ok "dev đọc được log pod"

if can get secrets/db-pass --as=dev; then
    bad "dev get được Secret db-pass qua API: Role của dev có quyền trên secrets" 2
fi
if can list secrets --as=dev; then
    bad "dev list được secrets qua API: Role của dev có quyền trên secrets" 2
fi
ok "dev không get và không list được secrets qua API"

printf 'checks=%d\n' "$checks"
exit 0
