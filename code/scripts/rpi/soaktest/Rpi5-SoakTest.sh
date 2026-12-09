#!/bin/bash
# MOTUS_KIOSK Raspberry Pi 5 soak test snapshot.
# Run as admin, manually or from admin's crontab.
set -u
set -o pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
umask 077
REPORT_DIR="/home/admin/soaktest"
mkdir -p -- "$REPORT_DIR" || exit 1
REPORT="$REPORT_DIR/motus-soak-$(date +%Y%m%d-%H%M%S).txt"
SERVICE=motus-shiny.service

# Prevent overlapping snapshots, without changing any kiosk services.
exec 9>"$REPORT_DIR/.motus-soak.lock"
flock -n 9 || { echo 'A snapshot is already running.' >&2; exit 1; }

{
    echo '=== MOTUS_KIOSK SOAK TEST ==='
    date
    hostname
    uptime

    echo
    echo '=== SHINY SERVICE ==='
    systemctl show "$SERVICE" \
        -p ActiveState -p SubState -p MainPID -p NRestarts \
        -p MemoryCurrent -p MemoryPeak -p CPUUsageNSec -p ActiveEnterTimestamp

    echo
    echo '=== SHINY PROCESS RESOURCES ==='
    pid=$(systemctl show "$SERVICE" -p MainPID --value)
    if [[ "$pid" =~ ^[1-9][0-9]*$ ]]; then
        ps -p "$pid" -o pid,user,etime,time,%cpu,%mem,rss,vsz,cmd
    else
        echo 'No active Shiny process found.'
    fi

    echo
    echo '=== SYSTEM MEMORY ==='
    free -h
    echo
    echo '=== SYSTEM MEMORY (BYTES) ==='
    free -b
    echo
    echo '=== TOP MEMORY PROCESSES ==='
    ps -eo pid,user,%cpu,%mem,rss,etime,cmd --sort=-rss | head -21

    echo
    echo '=== DISK SPACE ==='
    df -h /
    echo
    echo '=== DISK SPACE (BYTES) ==='
    df -B1 /

    echo
    echo '=== CPU TEMPERATURE ==='
    vcgencmd measure_temp
    echo
    echo '=== THROTTLING ==='
    vcgencmd get_throttled

    echo
    echo '=== SHINY HTTP RESPONSE ==='
    curl -sS -I --max-time 15 http://127.0.0.1:8081

    echo
    echo '=== OPENKIOSK PROCESSES ==='
    pgrep -afi '[o]penkiosk'
    echo
    echo '=== OPENKIOSK PROCESS RESOURCES ==='
    ps -eo pid,ppid,user,%cpu,%mem,rss,vsz,etime,comm | grep -i '[o]penkiosk'

    echo
    echo '=== PRIVILEGED DIAGNOSTICS ==='
    privileged_status=0
    # -k ignores cached credentials; -n prevents password prompts.
    /usr/bin/sudo -n -k /usr/local/sbin/Rpi5-SoakDiagnostics || privileged_status=$?
    if (( privileged_status == 0 )); then
        echo 'Privileged diagnostic collection: PASS'
    else
        echo "ERROR: Privileged diagnostic collection failed (exit $privileged_status)." >&2
    fi

    echo
    echo '=== END OF SOAK TEST SNAPSHOT ==='
    date
    exit "$privileged_status"
} 2>&1 | tee "$REPORT"
statuses=("${PIPESTATUS[@]}")
if (( statuses[1] != 0 )); then
    echo "Failed to write snapshot: $REPORT" >&2
    exit "${statuses[1]}"
fi
echo "Snapshot saved: $REPORT"
if (( statuses[0] != 0 )); then
    echo 'WARNING: Snapshot saved, but privileged diagnostics were incomplete.' >&2
    exit "${statuses[0]}"
fi
exit 0
