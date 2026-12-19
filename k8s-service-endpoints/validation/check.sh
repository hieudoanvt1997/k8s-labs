#!/usr/bin/env bash
# Self-check for the Service/EndpointSlice lab. Run it in the lab namespace.
#
#   validation/check.sh synced   # service/web has a ClusterIP, 3 web pods are Ready,
#                                # and its EndpointSlice lists exactly their IPs
#   validation/check.sh typo     # the EndpointSlice of service/web-typo lists
#                                # the same IPs as the Ready web pods
#
# Prints one OK line per check, or NOT YET with a hint, and exits non-zero.
set -uo pipefail
want=${1:?usage: check.sh <synced|typo>}

# IPs of web pods that are Ready and not being deleted, sorted, one per line.
ready_pod_ips() {
    kubectl get pods -l app=web -o jsonpath='{range .items[*]}{.metadata.deletionTimestamp}{"|"}{.status.podIP}{"|"}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' \
        | awk -F'|' '$1 == "" && $2 != "" && $3 == "True" { print $2 }' | sort
}

# Ready addresses listed by the EndpointSlices of Service $1, sorted.
slice_ips() {
    kubectl get endpointslices -l kubernetes.io/service-name="$1" \
        -o jsonpath='{range .items[*]}{range .endpoints[*]}{.addresses[0]} {.conditions.ready}{"\n"}{end}{end}' \
        | awk '$2 == "true" { print $1 }' | sort
}

# Selector of Service $1 as key=value pairs.
selector_of() {
    kubectl get service "$1" \
        -o go-template='{{range $k, $v := .spec.selector}}{{$k}}={{$v}} {{end}}' 2>/dev/null
}

oneline() { tr '\n' ' ' <<<"$1" | sed 's/ *$//'; }

case "$want" in
synced)
    cip=$(kubectl get service web -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
    if [[ -z "$cip" || "$cip" == "None" ]]; then
        echo "NOT YET  service/web not found, or it has no ClusterIP"
        echo "hint     kubectl apply -f manifests/web-service.yaml"
        exit 1
    fi
    echo "OK       service/web has ClusterIP $cip (selector $(selector_of web | sed 's/ *$//'))"
    # Pods and slice change for a few seconds after pods are replaced: require
    # the same good answer on 3 consecutive polls.
    good=0; n=0; pods=""; slice=""
    for _ in $(seq 40); do
        pods=$(ready_pod_ips); slice=$(slice_ips web)
        n=$(grep -c . <<<"$pods")
        if [[ $n == 3 && "$pods" == "$slice" ]]; then good=$((good + 1)); else good=0; fi
        (( good >= 3 )) && break
        sleep 1
    done
    if [[ $n != 3 ]]; then
        echo "NOT YET  $n of 3 web pods are Ready"
        echo "hint     kubectl get pods -l app=web; kubectl describe deployment web"
        exit 2
    fi
    echo "OK       3 web pods are Ready: $(oneline "$pods")"
    if (( good < 3 )); then
        echo "NOT YET  the EndpointSlice of web lists: $(oneline "${slice:-nothing}")"
        echo "hint     compare the selector of service/web with the pod labels:"
        echo "hint     kubectl get service web -o wide; kubectl get pods --show-labels"
        exit 3
    fi
    name=$(kubectl get endpointslices -l kubernetes.io/service-name=web \
           -o jsonpath='{.items[*].metadata.name}')
    echo "OK       EndpointSlice $name lists the same 3 IPs"
    ;;
typo)
    if ! kubectl get service web-typo >/dev/null 2>&1; then
        echo "NOT YET  service/web-typo not found"
        echo "hint     kubectl apply -f manifests/web-typo.yaml"
        exit 1
    fi
    good=0; pods=""; slice=""
    for _ in $(seq 15); do
        pods=$(ready_pod_ips); slice=$(slice_ips web-typo)
        if [[ -n "$pods" && "$pods" == "$slice" ]]; then good=$((good + 1)); else good=0; fi
        (( good >= 3 )) && break
        sleep 1
    done
    sel=$(selector_of web-typo | sed 's/ *$//')
    if [[ -z "$slice" ]]; then
        echo "NOT YET  the EndpointSlice of web-typo lists no pod (selector ${sel:-none})"
        echo "hint     no Ready pod carries that label; compare it with the web pods:"
        echo "hint     kubectl get pods -l app=web --show-labels"
        echo "hint     then change the selector: kubectl set selector service web-typo <key>=<value>"
        exit 2
    fi
    if (( good < 3 )); then
        echo "NOT YET  the EndpointSlice of web-typo lists $(oneline "$slice"), not the web pods"
        echo "hint     web pods: $(oneline "${pods:-none}"); selector of web-typo: ${sel:-none}"
        echo "hint     select the label every web pod carries, and leave the pod labels alone"
        exit 3
    fi
    echo "OK       service/web-typo selects $sel"
    echo "OK       the EndpointSlice of web-typo lists the same IPs as the web pods: $(oneline "$pods")"
    ;;
*)
    echo "usage: check.sh <synced|typo>" >&2
    exit 9
    ;;
esac
