#!/usr/bin/env bash
# Self-check for the admission path lab. Run it in the lab namespace.
#
#   bash validation/check.sh policy   # the policy is on for this namespace and
#                                     # really rejects a pod without label team
#   bash validation/check.sh web      # Deployment web has all its pods Ready
#   bash validation/check.sh report   # exercise: Job report has completed
#
# Prints one OK line per passing check, or NOT YET with a hint, and exits
# non-zero: 1 = setup missing, 2 = no pod was ever created, 3 = pods exist but
# are not Ready / not finished.
set -uo pipefail
want=${1:?usage: check.sh <policy|web|report>}
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}

policy() {
    if ! kubectl get validatingadmissionpolicy require-team-label >/dev/null 2>&1; then
        echo "NOT YET  ValidatingAdmissionPolicy require-team-label does not exist"
        echo "hint     kubectl apply -f manifests/policy.yaml"
        exit 1
    fi
    local action sel label
    action=$(kubectl get validatingadmissionpolicybinding require-team-label \
             -o jsonpath='{.spec.validationActions[*]}' 2>/dev/null)
    if [[ " $action " != *" Deny "* ]]; then
        echo "NOT YET  binding require-team-label has actions '${action:-none}', not Deny"
        echo "hint     kubectl apply -f manifests/policy.yaml"
        exit 1
    fi
    echo "OK       policy require-team-label is bound with action Deny"
    sel=$(kubectl get validatingadmissionpolicybinding require-team-label \
          -o jsonpath='{.spec.matchResources.namespaceSelector.matchLabels.team-label}')
    label=$(kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.team-label}')
    if [[ -z "$sel" || "$label" != "$sel" ]]; then
        echo "NOT YET  namespace $ns has team-label='${label:-}', the binding selects '${sel:-}'"
        echo "hint     kubectl label namespace $ns team-label=required"
        exit 1
    fi
    echo "OK       namespace $ns carries team-label=$label, so the binding applies here"
    # Ask the API server to create a pod without label team, without saving it.
    # A new policy takes a moment to reach the admission chain: retry.
    local out=""
    for _ in $(seq 10); do
        out=$(kubectl run probe --image=nginx --dry-run=server 2>&1)
        grep -q 'denied request' <<<"$out" && break
        sleep 1
    done
    if ! grep -q 'denied request' <<<"$out"; then
        echo "NOT YET  the API server accepted a pod without label team"
        echo "         $(head -n 1 <<<"$out")"
        echo "hint     kubectl get validatingadmissionpolicy require-team-label -o yaml"
        exit 1
    fi
    echo "OK       a pod without label team is rejected (server-side dry run)"
}

# Pods of an app, skipping pods that are being deleted.
live_pods() {
    kubectl get pods -l "app=$1" -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.deletionTimestamp}{"\n"}{end}' \
        | awk 'NF == 1 { print $1 }'
}

web() {
    local want_pods ready=0 n cond
    want_pods=$(kubectl get deployment web -o jsonpath='{.spec.replicas}' 2>/dev/null)
    if [[ -z "$want_pods" ]]; then
        echo "NOT YET  deployment web does not exist in namespace $ns"
        echo "hint     kubectl apply -f manifests/web.yaml"
        exit 1
    fi
    for _ in $(seq 20); do
        ready=$(kubectl get deployment web -o jsonpath='{.status.readyReplicas}')
        [[ "${ready:-0}" == "$want_pods" ]] && break
        sleep 1
    done
    n=$(live_pods web | grep -c .)
    if [[ "${ready:-0}" != "$want_pods" && "$n" == 0 ]]; then
        cond=$(kubectl get deployment web \
               -o jsonpath='{.status.conditions[?(@.type=="ReplicaFailure")].reason}')
        echo "NOT YET  deployment web exists, but no pod was created (ReplicaFailure: ${cond:-none})"
        echo "hint     the rejection is not in kubectl apply; read it on the ReplicaSet:"
        echo "hint     kubectl get events --field-selector reason=FailedCreate"
        exit 2
    fi
    if [[ "${ready:-0}" != "$want_pods" ]]; then
        echo "NOT YET  deployment web has ${ready:-0}/$want_pods pods Ready ($n pods exist)"
        echo "hint     pods were admitted; look at them: kubectl get pods -l app=web"
        exit 3
    fi
    echo "OK       deployment web has $ready/$want_pods pods Ready"
    local missing
    missing=$(kubectl get pods -l app=web -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.labels.team}{"\n"}{end}' \
              | awk 'NF == 1 { print $1 }' | paste -sd, -)
    if [[ -n "$missing" ]]; then
        echo "NOT YET  pods without label team: $missing"
        echo "hint     put team under spec.template.metadata.labels in manifests/web.yaml"
        exit 3
    fi
    echo "OK       every web pod carries label team"
}

report() {
    local n done_ msg=""
    if ! kubectl get job report >/dev/null 2>&1; then
        echo "NOT YET  job report does not exist in namespace $ns"
        echo "hint     kubectl apply -f manifests/report-job.yaml"
        exit 1
    fi
    # Give the Job controller a few seconds to create a pod or report why not.
    for _ in $(seq 15); do
        n=$(kubectl get pods -l job-name=report -o name | grep -c .)
        msg=$(kubectl get events --field-selector involvedObject.kind=Job,involvedObject.name=report,reason=FailedCreate \
              -o jsonpath='{.items[-1:].message}' 2>/dev/null)
        [[ "$n" != 0 || -n "$msg" ]] && break
        sleep 1
    done
    if [[ "$n" == 0 ]]; then
        echo "NOT YET  job report exists, but no pod was created"
        echo "hint     read the events of the Job: kubectl describe job report"
        exit 2
    fi
    done_=$(kubectl get job report -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}')
    if [[ "$done_" != True ]]; then
        echo "NOT YET  job report has $n pod(s) but is not Complete"
        echo "hint     kubectl wait --for=condition=complete job/report --timeout=120s"
        exit 3
    fi
    echo "OK       job report is Complete"
    echo "OK       its pod carries team=$(kubectl get pods -l job-name=report \
                                          -o jsonpath='{.items[0].metadata.labels.team}')"
}

case "$want" in
policy) policy ;;
web) web ;;
report) report ;;
*)
    echo "usage: check.sh <policy|web|report>" >&2
    exit 9
    ;;
esac
