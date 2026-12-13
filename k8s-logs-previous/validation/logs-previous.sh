#!/usr/bin/env bash
# Phép kiểm cho bài k8s-logs-previous.
#
#   0  mọi phép đều đạt
#   1  không có đúng một pod `api` Ready với restartCount bằng MAX_FAIL của
#      Deployment (app chạy lại mãi, vd. bộ đếm không nằm trong emptyDir)
#   2  `kubectl logs` không in dòng của lần chạy hiện tại (vd. app ghi log vào
#      file trong container thay vì stdout)
#   3  `kubectl logs --previous` không in đúng lần chạy ngay trước, hoặc vẫn in
#      được gì đó khi container chưa từng chạy lại
#   4  trên node, thư mục log của container không còn đúng file của hai lần
#      chạy cuối (kubelet không dọn container đã dừng như mặc định)
#   9  lỗi công cụ
#
# Dùng: logs-previous.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-180}
# Ba lần chạy lại cách nhau 10s, 20s, 40s, rồi kubelet dọn container cũ theo chu
# kỳ một phút: hạn chờ của negative (45s) không đủ, mà hết giờ sẽ trả nhầm mã 1.
(( WAIT < 180 )) && WAIT=180
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }
k()   { kubectl -n "$NS" "$@"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

k get deploy api >/dev/null 2>&1 || bad "không tìm thấy deploy/api" 1
max=$(k get deploy api -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="MAX_FAIL")].value}')
[[ "$max" =~ ^[0-9]+$ ]] || bad "deploy/api không có env MAX_FAIL dạng số" 1

# Chờ: đúng một pod, container ready, restartCount bằng MAX_FAIL.
deadline=$((SECONDS + WAIT)); state=""
while (( SECONDS < deadline )); do
    state=$(k get pods -l app=api -o jsonpath='{range .items[*]}{.status.containerStatuses[0].ready}/{.status.containerStatuses[0].restartCount}{"\n"}{end}' 2>/dev/null)
    [[ "$state" == "true/$max" ]] && break
    sleep 2
done
[[ "$state" == "true/$max" ]] \
    || bad "pod api: '$(echo $state)' (ready/restartCount) sau ${WAIT}s, cần đúng một pod true/$max" 1
ok "một pod api Ready, container đã chạy lại $max lần"

pod=$(k get pods -l app=api -o jsonpath='{.items[0].metadata.name}')
cur=$(k logs "$pod" 2>/dev/null)
[[ "$cur" == "lan chay $((max + 1)):"* ]] \
    || bad "kubectl logs in '${cur:-<rỗng>}', cần dòng của lần chạy $((max + 1))" 2
ok "kubectl logs in lần chạy $((max + 1))"

prev=$(k logs "$pod" --previous 2>/dev/null); pcode=$?
if (( max == 0 )); then
    (( pcode != 0 )) || bad "container chưa từng chạy lại mà --previous vẫn in '$prev'" 3
    ok "--previous báo lỗi khi container chưa từng chạy lại"
else
    [[ $pcode -eq 0 && "$prev" == "lan chay $max:"* ]] \
        || bad "--previous in '${prev:-<rỗng>}', cần dòng của lần chạy $max" 3
    ok "--previous in lần chạy $max, không xa hơn"
fi

# Tầng dưới API: thư mục log của container trên node, đọc qua endpoint /logs/
# của kubelet. Tên file là restartCount của lần chạy.
node=$(k get pod "$pod" -o jsonpath='{.spec.nodeName}')
uid=$(k get pod "$pod" -o jsonpath='{.metadata.uid}')
url="/api/v1/nodes/$node/proxy/logs/pods/${NS}_${pod}_${uid}/app/"
if (( max == 0 )); then want="0.log"; else want="$((max - 1)).log $max.log"; fi
files=""
while :; do
    files=$(kubectl get --raw "$url" 2>/dev/null | sed -n 's/.*>\(.*\)<\/a>/\1/p' | sort -n | tr '\n' ' ' | sed 's/ $//')
    [[ "$files" == "$want" ]] && break
    (( SECONDS < deadline + 90 )) || break
    sleep 3
done
[[ "$files" == "$want" ]] || bad "file log trên node $node: '${files:-<không đọc được>}', cần '$want'" 4
ok "trên node chỉ còn: $files"

printf 'checks=%d\n' "$checks"
exit 0
