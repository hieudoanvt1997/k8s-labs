#!/usr/bin/env bash
# Ba phép kiểm cho bài k8s-configmap-reload.
#
#   0  ba phép đều đạt
#   1  Deployment `web` không Available (vd. volume ConfigMap không mount được
#      nên container không chạy)
#   2  ConfigMap `web-config` không được mount dạng volume cả thư mục: thiếu
#      ConfigMap, không volume nào trỏ vào nó, hoặc mount qua subPath (file
#      subPath không bao giờ nhận bản cập nhật)
#   3  nginx đang chạy không trả đúng cấu hình hiện có trong ConfigMap (process
#      chưa đọc bản mới, hoặc đọc file khác)
#   9  lỗi công cụ
#
# Dùng: configmap-reload.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}; checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# 1 — web Available. Điều kiện của Deployment, không phải phase của pod: pod
# kẹt ContainerCreating vì FailedMount thì Deployment không bao giờ Available.
kubectl -n "$NS" wait --for=condition=Available deploy/web --timeout="${WAIT}s" >/dev/null 2>&1 \
  || bad "Deployment web trong $NS không Available sau ${WAIT}s" 1
ok "Deployment web Available"

# 2 — ConfigMap web-config tồn tại và được mount dạng volume, không qua subPath.
kubectl -n "$NS" get configmap web-config >/dev/null 2>&1 \
  || bad "không có ConfigMap web-config trong $NS" 2
vol=$(kubectl -n "$NS" get deploy web \
        -o jsonpath='{range .spec.template.spec.volumes[?(@.configMap.name=="web-config")]}{.name}{end}' 2>/dev/null)
[[ -n "$vol" ]] || bad "Deployment web không có volume nào trỏ vào ConfigMap web-config" 2
sub=$(kubectl -n "$NS" get deploy web \
        -o jsonpath="{range .spec.template.spec.containers[*].volumeMounts[?(@.name==\"$vol\")]}{.subPath}{end}" 2>/dev/null)
[[ -z "$sub" ]] || bad "volume $vol mount qua subPath '$sub': file đó không nhận bản cập nhật của ConfigMap" 2
ok "ConfigMap web-config mount dạng volume (volume $vol, không subPath)"

# 3 — process nginx trả đúng chuỗi đang có trong ConfigMap. So với dữ liệu
# trong API chứ không với một hằng số: phép kiểm đúng ở mọi bản v1/v2/v3.
want=$(kubectl -n "$NS" get configmap web-config -o jsonpath='{.data.default\.conf}' 2>/dev/null \
         | grep -o 'config=v[0-9]*' | head -1)
[[ -n "$want" ]] || bad "ConfigMap web-config không chứa chuỗi config=vN" 2
deadline=$((SECONDS + WAIT)); got=""
while (( SECONDS < deadline )); do
    got=$(kubectl -n "$NS" exec deploy/web -- curl -s -m 3 http://127.0.0.1/ 2>/dev/null | head -c 200)
    [[ "$got" == "$want" ]] && break
    sleep 2
done
[[ "$got" == "$want" ]] \
  || bad "nginx trả '${got:0:60}', ConfigMap đang là '$want'" 3
ok "nginx đang chạy trả $want, khớp ConfigMap"

printf 'checks=%d\n' "$checks"
exit 0
