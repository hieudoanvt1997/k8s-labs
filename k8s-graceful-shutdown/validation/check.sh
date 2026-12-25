#!/usr/bin/env bash
# Self-check for the graceful shutdown lab: does Deployment web keep serving
# for a while after one of its pods is deleted, and did the last load run
# through Service web lose any request?
#
#   validation/check.sh                # reads /tmp/load.txt
#   validation/check.sh <load-file>    # one line per request: <pod> 200 0, or 000 <curl exit>
#
# Three checks. Prints one OK or NOT YET line per check, a hint under the
# NOT YET, and exits at the first check that does not pass: 1 preStop,
# 2 grace period, 3 failed requests.
set -uo pipefail
file=${1:-/tmp/load.txt}
spec='{.spec.template.spec'

# 1 - a preStop sleep delays the stop signal after the pod is deleted.
pre=$(kubectl get deploy/web -o jsonpath="$spec.containers[0].lifecycle.preStop.sleep.seconds}" \
    2>/dev/null)
if [[ -z "$pre" || "$pre" -lt 5 ]]; then
    echo "NOT YET  Deployment web: no preStop sleep, the stop signal comes as soon as a pod is deleted"
    echo "hint     add lifecycle.preStop.sleep.seconds (10) to the container web"
    exit 1
fi
echo "OK       Deployment web: preStop sleeps ${pre}s before the stop signal"

# 2 - what is left of the grace period after preStop covers the longest
# request of the app: /slow takes about 20 s.
grace=$(kubectl get deploy/web -o jsonpath="$spec.terminationGracePeriodSeconds}" 2>/dev/null)
grace=${grace:-30}
left=$((grace - pre))
if (( left < 25 )); then
    echo "NOT YET  terminationGracePeriodSeconds ${grace} leaves ${left}s after preStop, /slow needs ~20s"
    echo "hint     set terminationGracePeriodSeconds to at least $((pre + 25))"
    exit 2
fi
echo "OK       terminationGracePeriodSeconds ${grace}: ${left}s left after preStop"

# 3 - the last load run did not lose a request.
if [[ ! -s "$file" ]]; then
    echo "NOT YET  no load result in $file"
    echo "hint     run the load command of the lab, it writes $file"
    exit 3
fi
total=$(grep -c . "$file")
failed=$(awk '$2 != 200' "$file" | grep -c .)
if (( failed > 0 )); then
    echo "NOT YET  $failed of $total requests failed in the last load run ($file)"
    echo "hint     awk '\$2 != 200' $file | sort | uniq -c"
    exit 3
fi
echo "OK       last load run: $total requests, none failed"
