#!/usr/bin/env bash
# Phép kiểm cho bài k8s-rbac-get-list.
#
#   0  mọi phép đều đạt
#   1  người dùng dev không get được pod web (Role thiếu verb get)
#   2  người dùng dev không list được pod (Role thiếu verb list)
#   3  người dùng qa sai phạm vi: list được mọi pod (Role thiếu resourceNames),
#      hoặc không đọc được pod web kể cả khi lọc bằng metadata.name
#   9  lỗi công cụ
#
# Mọi phép kiểm hỏi API server bằng impersonation (--as): RBAC authorizer trả
# lời đúng như khi chính người dùng đó gửi request.
#
# Dùng: rbac-get-list.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# `auth can-i` thoát 0 khi yes, 1 khi no; mã khác là lỗi công cụ.
can() {
    local out rc
    out=$(kubectl -n "$NS" auth can-i "$@" 2>&1); rc=$?
    if (( rc > 1 )); then bad "auth can-i $* lỗi: $out" 9; fi
    return "$rc"
}

# RBAC authorizer đọc Role/RoleBinding qua informer: vừa apply xong có thể trễ
# một nhịp. Phép kiểm "phải được phép" thử lại tới hạn chờ; phép kiểm "phải bị
# từ chối" chạy sau các phép đã được phép, nên lúc đó cache đã có Role.
WAIT=${2:-20}; (( WAIT > 20 )) && WAIT=20
eventually() {
    local deadline=$((SECONDS + WAIT))
    while :; do
        "$@" && return 0
        (( SECONDS >= deadline )) && return 1
        sleep 1
    done
}
qa_web() {
    kubectl -n "$NS" get pods --as=qa --field-selector metadata.name=web -o name >/dev/null 2>&1
}

eventually can get pods/web --as=dev || bad "dev không get được pods/web" 1
ok "dev get được pods/web"

eventually can list pods --as=dev || bad "dev không list được pods" 2
ok "dev list được pods"

eventually qa_web || bad "qa không list được pod web kể cả với --field-selector metadata.name=web" 3
ok "qa list được pod web khi lọc --field-selector metadata.name=web"

if can list pods --as=qa; then
    bad "qa list được mọi pod: Role của qa không giới hạn resourceNames" 3
fi
ok "qa không list được pod nếu không lọc theo tên"

printf 'checks=%d\n' "$checks"
exit 0
