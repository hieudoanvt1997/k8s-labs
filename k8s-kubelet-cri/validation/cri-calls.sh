#!/usr/bin/env bash
# Print the CRI calls that containerd logged for one pod, oldest first.
#
#   bash validation/cri-calls.sh <pod> [node]
#
# containerd's CRI plugin logs every call the kubelet makes, at level info:
#   RunPodSandbox for ...           create the pod sandbox
#   PullImage "..."                 pull an image
#   CreateContainer within sandbox  create a container inside a sandbox
#   StartContainer for "..."        start the process of that container
# and then the answer ("... returns ...") or the error ("... failed").
# StopPodSandbox and StopContainer lines are kept too; Remove* lines are not.
# The script reads containerd's journal on the node and keeps only the lines
# of one pod of the current namespace: its sandboxes, the containers created
# in them, and the pulls of its images from its first RunPodSandbox on.
# Each line: <time, UTC>  <call>  [<end of the error, if any>].
# IDs are cut to 13 characters, the way crictl prints them.
set -euo pipefail

pod=${1:?usage: cri-calls.sh <pod> [node]}
node=${2:-lab-worker}
ns=$(kubectl config view --minify -o jsonpath='{..namespace}')
ns=${ns:-default}
images=$(kubectl get pod "$pod" -o jsonpath='{.spec.containers[*].image}' 2>/dev/null || true)

docker exec "$node" journalctl -u containerd -o cat --no-pager \
  | awk -v pod="$pod" -v ns="$ns" -v images="$images" '
    # idq(prefix): the hex ID that follows prefix + a double quote in msg.
    function idq(prefix,    s) {
        if (!match(msg, prefix "\"[0-9a-f]+\"")) return ""
        s = substr(msg, RSTART + length(prefix) + 1, RLENGTH - length(prefix) - 2)
        return s
    }
    BEGIN { n = split(images, im, " ") }
    # Only the request and answer lines of CRI calls.
    !/ msg="(RunPodSandbox|StopPodSandbox|PullImage|CreateContainer|StartContainer|StopContainer) / { next }
    {
        line = $0
        gsub(/\\"/, "\001", line)                 # quotes escaped inside msg and error
        t = line; sub(/^time="[^T]*T/, "", t); t = substr(t, 1, 12)
        msg = line; sub(/^.* msg="/, "", msg); err = ""
        if (match(msg, /" error="/)) {
            err = substr(msg, RSTART + 9); msg = substr(msg, 1, RSTART - 1); sub(/"$/, "", err)
        } else sub(/"$/, "", msg)
        gsub(/\001/, "\"", msg); gsub(/\001/, "\"", err)

        keep = 0
        if (msg ~ /^RunPodSandbox for /) {
            if (index(msg, "name:\"" pod "\"") && index(msg, "namespace:\"" ns "\"")) {
                keep = 1; started = 1
                id = idq("returns sandbox id "); if (id != "") sb[id] = 1
            }
        } else if (msg ~ /^StopPodSandbox for /) {
            id = idq("for "); keep = (id in sb)
        } else if (msg ~ /^CreateContainer within sandbox /) {
            id = idq("within sandbox ")
            if (id in sb) {
                keep = 1
                id = idq("returns container id "); if (id != "") ct[id] = 1
            }
        } else if (msg ~ /^(Start|Stop)Container for /) {
            id = idq("for "); keep = (id in ct)
        } else if (msg ~ /^PullImage / && started) {
            for (i = 1; i <= n; i++) if (index(msg, "PullImage \"" im[i] "\"") == 1) keep = 1
        }
        if (!keep) next

        # The useful end of a runtime error: its last two ": " parts.
        if (err != "") {
            k = split(err, part, ": ")
            if (k >= 2) err = part[k - 1] ": " part[k]
            err = "  [" err "]"
        }
        print t "  " msg err
    }' \
  | sed -E 's/  uid:"[^"]*"//; s/([0-9a-f]{13})[0-9a-f]{51}/\1/g'
