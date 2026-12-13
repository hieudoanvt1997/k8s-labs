#!/usr/bin/env bash
# Năm phép kiểm cho bài k8s-pod-security-baseline.
#
# Exit code PHÂN LOẠI lỗi. Phân biệt "không có gì chạy" với "chạy nhưng không
# làm cứng" là cả điểm của bài: một bộ kiểm chỉ biết đếm pod sẽ cho qua một
# deployment chạy ngon lành mà mở toang mọi quyền.
#
#   0  năm phép đều đạt
#   1  namespace thiếu nhãn Pod Security Admission
#   2  không pod nào chạy được            → negative/privileged-deploy.yaml
#   3  pod chạy nhưng securityContext không đạt → negative/no-hardening.yaml
#   9  lỗi công cụ
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1
WAIT=${2:-90}
WANT=2
checks=0

ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
# jsonpath đứng trước, phần còn lại bung ra làm nhiều tham số — xem ghi chú
# trong validation của bài k8s-reconciliation-loop.
jp()  { local path=$1; shift; kubectl -n "$NS" get "$@" -o jsonpath="$path" 2>/dev/null; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 \
  || bad "không kết nối được cluster" 9

# 1 — namespace phải đang cưỡng chế baseline. Không có nhãn này thì mọi thứ
#     dưới đây chỉ là thiện chí của người viết manifest.
enforce=$(kubectl get ns "$NS" \
    -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}' 2>/dev/null)
[[ "$enforce" == "baseline" || "$enforce" == "restricted" ]] \
  || bad "namespace $NS đang enforce '${enforce:-<không có>}', cần baseline" 1
ok "namespace cưỡng chế profile $enforce"

# 2 — đủ pod Ready, trong hạn chờ
deadline=$((SECONDS + WAIT)); ready=0
while (( SECONDS < deadline )); do
    ready=$(jp '{.status.readyReplicas}' deploy/web); ready=${ready:-0}
    [[ "$ready" == "$WANT" ]] && break
    sleep 2
done
[[ "$ready" == "$WANT" ]] \
  || bad "chỉ $ready/$WANT pod Ready sau ${WAIT}s — không pod nào chạy được" 2
ok "$WANT pod Ready"

# 3 — leo thang quyền bị chặn
esc=$(jp '{.spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation}' deploy/web)
[[ "$esc" == "false" ]] \
  || bad "allowPrivilegeEscalation = ${esc:-<không đặt>}, phải là false" 3
ok "allowPrivilegeEscalation = false"

# 4 — bỏ hết capability rồi mới thêm lại
drop=$(jp '{.spec.template.spec.containers[0].securityContext.capabilities.drop}' deploy/web)
[[ "$drop" == '["ALL"]' ]] \
  || bad "capabilities.drop = ${drop:-<không đặt>}, phải là [\"ALL\"]" 3
ok "capabilities.drop = [ALL]"

# 5 — rootfs chỉ đọc, và không gắn token ServiceAccount
ro=$(jp '{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}' deploy/web)
[[ "$ro" == "true" ]] || bad "readOnlyRootFilesystem = ${ro:-<không đặt>}, phải là true" 3
tok=$(jp '{.spec.template.spec.automountServiceAccountToken}' deploy/web)
[[ "$tok" == "false" ]] || bad "automountServiceAccountToken = ${tok:-<không đặt>}, phải là false" 3
ok "rootfs chỉ đọc, không gắn token ServiceAccount"

printf 'checks=%d\n' "$checks"
exit 0
