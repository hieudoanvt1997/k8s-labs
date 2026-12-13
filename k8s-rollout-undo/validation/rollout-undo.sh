#!/usr/bin/env bash
# Phép kiểm cho bài k8s-rollout-undo.
#
#   0  mọi phép đều đạt
#   1  không có deployment/web, hoặc rollout chưa xong (pod không Ready)
#   2  Deployment không chạy bản v1 (APP_VERSION trong pod template khác v1)
#   3  ReplicaSet đang chạy không phải ReplicaSet cũ được dùng lại: không có
#      annotation revision-history, revision không phải số lớn nhất, hoặc có hai
#      ReplicaSet cho cùng một pod template
#   9  lỗi công cụ
#
# Dùng: rollout-undo.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-90}
# Rollout của hai pod nginx cần vài chục giây trên cụm mới; hạn chờ của
# negative ngắn hơn thì một Deployment khoẻ cũng trả nhầm mã 1.
(( WAIT < 90 )) && WAIT=90
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

kubectl -n "$NS" get deployment web >/dev/null 2>&1 || bad "không tìm thấy deployment/web" 1

# Rollout xong: controller đã đọc generation mới nhất, và mọi replica đều là
# bản mới, Ready, không còn pod cũ.
deadline=$((SECONDS + WAIT)); st=""
while (( SECONDS < deadline )); do
    st=$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.generation} {.status.observedGeneration} {.spec.replicas} {.status.replicas} {.status.updatedReplicas} {.status.readyReplicas}' 2>/dev/null)
    read -r gen obs want cur upd rdy <<<"$st"
    [[ -n "${rdy:-}" && "$obs" == "$gen" && "$cur" == "$want" && "$upd" == "$want" && "$rdy" == "$want" ]] && break
    st=""
    sleep 2
done
[[ -n "$st" ]] || bad "deployment/web chưa rollout xong sau ${WAIT}s" 1
ok "deployment/web rollout xong, $want/$want pod Ready"

ver=$(kubectl -n "$NS" get deployment web -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="APP_VERSION")].value}')
[[ "$ver" == "v1" ]] || bad "deployment/web đang chạy APP_VERSION=${ver:-<rỗng>}, không phải v1" 2
ok "deployment/web chạy APP_VERSION=v1"

# Bảng ReplicaSet: revision, revision-history, APP_VERSION, replicas.
rows=$(kubectl -n "$NS" get rs -l app=web -o jsonpath='{range .items[*]}{.metadata.annotations.deployment\.kubernetes\.io/revision}{"|"}{.metadata.annotations.deployment\.kubernetes\.io/revision-history}{"|"}{.spec.template.spec.containers[0].env[0].value}{"|"}{.spec.replicas}{"\n"}{end}')
[[ -n "$rows" ]] || bad "không tìm thấy ReplicaSet nào của deployment/web" 3

nrs=$(grep -c . <<<"$rows")
nver=$(cut -d'|' -f3 <<<"$rows" | sort -u | grep -c .)
[[ "$nrs" == "$nver" ]] || bad "$nrs ReplicaSet cho $nver pod template: undo đã tạo ReplicaSet mới thay vì dùng lại" 3
ok "$nrs ReplicaSet cho $nver pod template, không có ReplicaSet trùng template"

drev=$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}')
maxrev=$(cut -d'|' -f1 <<<"$rows" | sort -n | tail -1)
cur=$(awk -F'|' '$3=="v1"' <<<"$rows")
crev=$(cut -d'|' -f1 <<<"$cur"); chist=$(cut -d'|' -f2 <<<"$cur")
[[ "$crev" == "$maxrev" && "$crev" == "$drev" ]] \
    || bad "ReplicaSet v1 mang revision $crev, Deployment mang $drev, số lớn nhất là $maxrev" 3
ok "ReplicaSet v1 mang revision lớn nhất ($crev), khớp Deployment"
[[ -n "$chist" ]] || bad "ReplicaSet v1 không có revision-history: chưa từng được dùng lại sau một lần undo" 3
ok "ReplicaSet v1 có revision-history $chist"

printf 'checks=%d\n' "$checks"
exit 0
