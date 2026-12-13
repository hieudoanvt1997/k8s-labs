#!/usr/bin/env bash
# Phép kiểm cho bài k8s-job-backofflimit.
#
#   0  mọi phép đều đạt
#   1  Job never không hỏng vì backoffLimit (hoàn thành, hết giờ, hoặc lý do khác)
#   2  Job never không để lại đúng backoffLimit+1 pod Failed — Job controller
#      không còn tạo pod mới cho mỗi lần chạy lại (vd. restartPolicy OnFailure)
#   3  Job onfailure không hỏng vì backoffLimit, hoặc Job controller đã tạo hơn
#      một pod cho nó (vd. restartPolicy Never)
#   9  lỗi công cụ
#
# Dùng: job-backofflimit.sh <namespace> [wait_seconds]
set -uo pipefail

if [[ $# -lt 1 ]]; then printf '  LỖI   thiếu tham số namespace\n' >&2; exit 9; fi
NS=$1; WAIT=${2:-150}
# Job hỏng sau ba lần chạy cách nhau 10s, 20s: hạn chờ của negative (45s) không
# đủ, mà một negative hết giờ sẽ trả nhầm mã 1.
(( WAIT < 150 )) && WAIT=150
checks=0
ok()  { checks=$((checks+1)); printf '  ok    %s\n' "$1"; }
bad() { printf '  LỖI   %s\n' "$1" >&2; exit "$2"; }

command -v kubectl >/dev/null || bad "không có kubectl trong PATH" 9
kubectl cluster-info --request-timeout=10s >/dev/null 2>&1 || bad "không kết nối được cluster" 9

# In "Failed <reason>", "Complete" hoặc rỗng khi Job chưa kết thúc.
job_end() {
    kubectl -n "$NS" get job "$1" -o jsonpath='{range .status.conditions[?(@.status=="True")]}{.type} {.reason}{"\n"}{end}' 2>/dev/null \
        | grep -E '^(Failed|Complete) ' | head -1
}
wait_end() {
    local job=$1 deadline=$((SECONDS + WAIT)) st=""
    while (( SECONDS < deadline )); do
        st=$(job_end "$job")
        [[ -n "$st" ]] && break
        sleep 2
    done
    printf '%s' "$st"
}
pods_of() {
    kubectl -n "$NS" get pods -l "batch.kubernetes.io/job-name=$1" \
        -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}' 2>/dev/null
}

kubectl -n "$NS" get job never >/dev/null 2>&1 || bad "không tìm thấy job/never" 1
st=$(wait_end never)
[[ "$st" == "Failed BackoffLimitExceeded" ]] \
    || bad "job/never kết thúc với '${st:-chưa kết thúc sau ${WAIT}s}', không phải Failed BackoffLimitExceeded" 1
ok "job/never: Failed BackoffLimitExceeded"

limit=$(kubectl -n "$NS" get job never -o jsonpath='{.spec.backoffLimit}')
want=$((limit + 1))
failed=$(pods_of never | grep -c '^Failed$')
total=$(pods_of never | grep -c .)
[[ "$failed" == "$want" && "$total" == "$want" ]] \
    || bad "job/never còn $total pod ($failed Failed), cần đúng $want pod Failed (backoffLimit+1)" 2
ok "job/never để lại $want pod Failed"

restarts=$(kubectl -n "$NS" get pods -l batch.kubernetes.io/job-name=never \
             -o jsonpath='{.items[*].status.containerStatuses[0].restartCount}' | tr ' ' '\n' | sort -u)
[[ "$restarts" == "0" ]] || bad "pod của job/never có container bị khởi động lại (restartCount: $restarts)" 2
ok "không pod nào của job/never bị kubelet khởi động lại container"

kubectl -n "$NS" get job onfailure >/dev/null 2>&1 || bad "không tìm thấy job/onfailure" 3
st=$(wait_end onfailure)
[[ "$st" == "Failed BackoffLimitExceeded" ]] \
    || bad "job/onfailure kết thúc với '${st:-chưa kết thúc sau ${WAIT}s}', không phải Failed BackoffLimitExceeded" 3
ok "job/onfailure: Failed BackoffLimitExceeded"

# Job controller tạo pod nào thì ghi event SuccessfulCreate trên Job. Pod có thể
# đã bị xoá, event thì còn.
created=$(kubectl -n "$NS" get events --field-selector involvedObject.kind=Job,involvedObject.name=onfailure,reason=SuccessfulCreate \
            -o jsonpath='{range .items[*]}{.count}{"\n"}{end}' 2>/dev/null | awk '{s+=$1} END {print s+0}')
left=$(pods_of onfailure | grep -c .)
[[ "$created" == "1" && "$left" -le 1 ]] \
    || bad "job/onfailure: Job controller tạo $created pod, còn $left pod — các lần chạy lại không nằm trong một pod" 3
ok "job/onfailure: Job controller chỉ tạo 1 pod, còn lại $left pod"

printf 'checks=%d\n' "$checks"
exit 0
