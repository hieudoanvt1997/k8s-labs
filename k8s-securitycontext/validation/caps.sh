#!/usr/bin/env bash
# Show who the main process (PID 1) of a container runs as, and which Linux
# capabilities it holds, read from /proc/1/status inside the container.
#
#   validation/caps.sh <pod|deploy/name>
#
# CapEff: capabilities the process can use now.
# CapBnd: the bounding set, the most the process (or a program it starts)
#         could ever get back.
# The hex masks are decoded into capability names (bit numbers from
# linux/capability.h).
set -uo pipefail
target=${1:?usage: caps.sh <pod|deploy/name>}
names=(CHOWN DAC_OVERRIDE DAC_READ_SEARCH FOWNER FSETID KILL SETGID SETUID SETPCAP
       LINUX_IMMUTABLE NET_BIND_SERVICE NET_BROADCAST NET_ADMIN NET_RAW IPC_LOCK
       IPC_OWNER SYS_MODULE SYS_RAWIO SYS_CHROOT SYS_PTRACE SYS_PACCT SYS_ADMIN
       SYS_BOOT SYS_NICE SYS_RESOURCE SYS_TIME SYS_TTY_CONFIG MKNOD LEASE
       AUDIT_WRITE AUDIT_CONTROL SETFCAP MAC_OVERRIDE MAC_ADMIN SYSLOG WAKE_ALARM
       BLOCK_SUSPEND AUDIT_READ PERFMON BPF CHECKPOINT_RESTORE)

status=$(kubectl exec "$target" -- cat /proc/1/status) || exit 1
uid=$(awk '/^Uid:/ {print $2}' <<<"$status")
gid=$(awk '/^Gid:/ {print $2}' <<<"$status")
echo "uid $uid  gid $gid"
for field in CapEff CapBnd; do
    hex=$(awk -v f="$field:" '$1 == f {print $2}' <<<"$status")
    mask=$((16#$hex))
    list=()
    for i in "${!names[@]}"; do
        (( (mask >> i) & 1 )) && list+=("${names[$i]}")
    done
    echo "$field $hex  ${#list[@]} capabilities"
    if (( ${#list[@]} > 0 )); then
        printf '%s\n' "${list[@]}" | xargs -n 7 | sed 's/^/  /'
    fi
done
