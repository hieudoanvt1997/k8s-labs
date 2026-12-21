#!/usr/bin/env bash
# Self-check for the QoS and eviction lab. Run it in the lab namespace.
#
#   validation/check.sh ready        # steady, idle, hungry Running, each in its QoS class
#   validation/check.sh evicted      # kubelet evicted hungry; steady and idle still Running
#   validation/check.sh ranking      # second round: kubelet evicted idle, steady still Running
#   validation/check.sh guaranteed   # pod worker (exercise) is in the Guaranteed class
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <ready|evicted|ranking|guaranteed>}

phase() { kubectl get pod "$1" -o jsonpath='{.status.phase}' 2>/dev/null; }
qos()   { kubectl get pod "$1" -o jsonpath='{.status.qosClass}' 2>/dev/null; }

# expect_running <pod> <QoS class> <exit code>
expect_running() {
    local p=$1 class=$2 code=$3 ph=""
    for _ in $(seq 10); do
        ph=$(phase "$p"); [[ "$ph" == Running ]] && break; sleep 1
    done
    if [[ "$ph" != Running ]]; then
        echo "NOT YET  pod $p is ${ph:-missing}, expected Running"
        detail=$(kubectl get pod "$p" -o jsonpath='{.status.reason} {.status.message}' 2>/dev/null)
        [[ -n "${detail// /}" ]] && echo "detail   $detail"
        kubectl get events --field-selector "involvedObject.name=$p" \
            --sort-by=.metadata.creationTimestamp --no-headers \
            -o custom-columns=R:.reason,FROM:.reportingComponent,M:.message 2>/dev/null \
            | tail -n 3 | sed 's/^/event    /'
        echo "hint     kubectl get pod $p -o wide; kubectl describe pod $p"
        exit "$code"
    fi
    if [[ "$(qos "$p")" != "$class" ]]; then
        echo "NOT YET  pod $p is in QoS class $(qos "$p"), expected $class"
        echo "hint     compare its resources block with manifests/pods.yaml"
        exit "$code"
    fi
    echo "OK       pod $p is Running, QoS class $class"
}

case "$want" in
ready)
    expect_running steady Guaranteed 1
    expect_running idle BestEffort 1
    expect_running hungry Burstable 1
    ;;
evicted)
    ph="" reason=""
    for _ in $(seq 20); do
        ph=$(phase hungry)
        reason=$(kubectl get pod hungry -o jsonpath='{.status.reason}' 2>/dev/null)
        [[ "$ph" == Failed ]] && break
        sleep 1
    done
    if [[ "$ph" != Failed || "$reason" != Evicted ]]; then
        echo "NOT YET  pod hungry is ${ph:-missing}${reason:+ ($reason)}, expected Failed (Evicted)"
        echo "hint     lower the threshold, then start the load:"
        echo "hint     bash validation/set-eviction-threshold.sh lab-worker 500"
        echo "hint     kubectl exec hungry -- touch /tmp/load"
        exit 2
    fi
    echo "OK       pod hungry is Failed, reason Evicted"
    # firstTimestamp has a resolution of one second: only a strictly earlier
    # eviction of another pod counts as "before hungry".
    ev=$(kubectl get events --field-selector reason=Evicted \
         -o jsonpath='{range .items[*]}{.firstTimestamp} {.involvedObject.name}{"\n"}{end}' 2>/dev/null)
    th=$(awk '$2 == "hungry" { print $1; exit }' <<<"$ev")
    early=$(awk -v t="$th" '$2 != "hungry" && $1 < t { print $2 }' <<<"$ev" | tr '\n' ' ')
    if [[ -n "${early// /}" ]]; then
        echo "NOT YET  kubelet evicted ${early% } before hungry"
        echo "hint     hungry must grow slowly enough for kubelet's per-pod figures to follow"
        exit 3
    fi
    echo "OK       no pod was evicted before hungry"
    pi=$(phase idle); ps=$(phase steady)
    if [[ "$ps" != Running && "$pi" == Running ]]; then
        echo "NOT YET  pod steady is ${ps:-missing} while idle is still Running"
        echo "hint     steady stays under its request; kubelet takes idle first"
        exit 3
    fi
    echo "OK       steady is not lost while idle runs (idle: ${pi:-missing}, steady: ${ps:-missing})"
    if [[ "$(qos steady)" != Guaranteed ]]; then
        echo "NOT YET  pod steady is in QoS class $(qos steady), expected Guaranteed"
        exit 3
    fi
    echo "OK       pod steady is in QoS class Guaranteed"
    ;;
ranking)
    # The phase of an evicted pod depends on the exit code of its container
    # (nginx exits 0 when stopped), and status.reason may stay empty: check
    # the Evicted event written by kubelet instead.
    n=0
    for _ in $(seq 20); do
        n=$(kubectl get events --field-selector involvedObject.name=idle,reason=Evicted \
            -o name 2>/dev/null | wc -l)
        (( n > 0 )) && break
        sleep 1
    done
    ph=$(phase idle)
    if (( n == 0 )) || [[ "$ph" == Running ]]; then
        echo "NOT YET  pod idle is ${ph:-missing}, no Evicted event from kubelet yet"
        echo "hint     raise the threshold again, create filler and start its load:"
        echo "hint     bash validation/set-eviction-threshold.sh lab-worker 500"
        echo "hint     kubectl apply -f manifests/filler.yaml"
        echo "hint     kubectl exec filler -- touch /tmp/load"
        exit 5
    fi
    echo "OK       kubelet evicted pod idle (phase $ph)"
    ps=$(phase steady)
    if [[ "$ps" != Running ]]; then
        echo "NOT YET  pod steady is ${ps:-missing}, expected Running"
        echo "hint     steady stays under its request and has the default priority;"
        echo "hint     kubelet takes idle, then filler (still over its request), before steady"
        exit 5
    fi
    echo "OK       pod steady is still Running, QoS class $(qos steady)"
    ev=$(kubectl get events --field-selector reason=Evicted \
         -o jsonpath='{range .items[*]}{.firstTimestamp} {.involvedObject.name}{"\n"}{end}' 2>/dev/null)
    th=$(awk '$2 == "hungry" { print $1; exit }' <<<"$ev")
    ti=$(awk '$2 == "idle" { print $1; exit }' <<<"$ev")
    if [[ -z "$th" || -z "$ti" || "$ti" < "$th" ]]; then
        echo "NOT YET  expected hungry evicted before idle (hungry: ${th:-none}, idle: ${ti:-none})"
        exit 5
    fi
    echo "OK       kubelet evicted hungry first, then idle"
    ;;
guaranteed)
    ph=""
    for _ in $(seq 20); do
        ph=$(phase worker); [[ "$ph" == Running ]] && break; sleep 1
    done
    if [[ "$ph" != Running ]]; then
        echo "NOT YET  pod worker is ${ph:-missing}, expected Running"
        echo "hint     kubectl apply -f manifests/worker.yaml"
        exit 4
    fi
    class=$(qos worker)
    res=$(kubectl get pod worker -o jsonpath='{.spec.containers[0].resources}')
    if [[ "$class" != Guaranteed ]]; then
        echo "NOT YET  pod worker is in QoS class $class: $res"
        echo "hint     Guaranteed needs limits = requests for BOTH cpu and memory"
        echo "hint     in every container; the class is fixed when the pod is"
        echo "hint     created, so delete the pod and create it again"
        exit 4
    fi
    adj=$(kubectl exec worker -- cat /proc/1/oom_score_adj)
    echo "OK       pod worker is Running, QoS class Guaranteed: $res"
    echo "OK       oom_score_adj of its main process is $adj"
    ;;
*)
    echo "usage: check.sh <ready|evicted|ranking|guaranteed>" >&2
    exit 9
    ;;
esac
