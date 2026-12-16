#!/usr/bin/env bash
# MOTUS_KIOSK RPi5 supervisor — v022 development candidate (OpenKiosk 115).
# Run as the kiosk account from Labwc autostart, not as root.
set -u
CONFIG=/etc/motus-kiosk/startup.conf
SPLASH_DIR=/usr/local/lib/motus-kiosk/splash
SHINY_URL=http://127.0.0.1:8081/
SERVICE=motus-shiny.service
BROWSER=/bin/OpenKiosk
HttpCheckIntervalSec=3
HttpTimeoutSec=3
ExtendedLoadingThresholdSec=30
OutOfServiceThresholdSec=120
BrowserRestartDelaySec=5
ConsecutiveHttpFailures=3
MonitorShinyInvocationID=true
BrowserTerminationTimeoutSec=10

log() { logger -t motus-openkiosk -- "$*"; }
if [[ -r "$CONFIG" ]]; then
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        case "$key" in
            HttpCheckIntervalSec|HttpTimeoutSec|ExtendedLoadingThresholdSec|OutOfServiceThresholdSec|BrowserRestartDelaySec|ConsecutiveHttpFailures|BrowserTerminationTimeoutSec)
                if [[ "$value" =~ ^[1-9][0-9]{0,3}$ ]] && ((value <= 3600)); then
                    printf -v "$key" '%s' "$value"
                else
                    log "Invalid configuration: $key=$value; using default"
                fi ;;
            MonitorShinyInvocationID)
                case "$value" in
                    true|false) MonitorShinyInvocationID=$value ;;
                    *) log "Invalid configuration: $key=$value; using default" ;;
                esac ;;
        esac
    done < "$CONFIG"
else
    log "Startup configuration missing; using defaults"
fi
if (( OutOfServiceThresholdSec <= ExtendedLoadingThresholdSec )); then
    log "Conflicting splash thresholds; using defaults"
    ExtendedLoadingThresholdSec=30
    OutOfServiceThresholdSec=120
fi
if [[ -z ${XDG_RUNTIME_DIR:-} || ! -d "$XDG_RUNTIME_DIR" ]]; then
    log "ERROR: graphical runtime directory missing"
    exit 1
fi
exec 9>"$XDG_RUNTIME_DIR/motus-openkiosk.lock" || exit 1
if ! flock -n 9; then
    log "Another supervisor is already running"
    exit 0
fi

browser_pid=
splash_pid=
current_splash=
stop_child() {
    local pid="$1" timeout="$2" i
    [[ -n "$pid" ]] || return 0
    if kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        for ((i=0; i<timeout; i++)); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 1
        done
        if kill -0 "$pid" 2>/dev/null; then
            log "Child termination timeout; forcing termination PID=$pid"
            kill -KILL "$pid" 2>/dev/null || true
        fi
    fi
    wait "$pid" 2>/dev/null || true
}
stop_browser() {
    if [[ -n "$browser_pid" ]]; then
        log "Terminating OpenKiosk PID=$browser_pid"
        stop_child "$browser_pid" "$BrowserTerminationTimeoutSec"
        browser_pid=
    fi
}
stop_splash() {
    stop_child "$splash_pid" 2
    splash_pid=
    current_splash=
}
cleanup() { stop_browser; stop_splash; }
trap cleanup EXIT
trap 'log "Supervisor shutdown requested"; exit 0' TERM INT HUP

show_splash() {
    local image="$1" old new
    if [[ "$image" == "$current_splash" && -n "$splash_pid" ]] &&
       kill -0 "$splash_pid" 2>/dev/null; then
        return
    fi
    if [[ ! -r "$SPLASH_DIR/$image" ]]; then
        log "Missing splash image: $image"
        image=MotusKioskLoading.png
    fi
    old=$splash_pid
    /usr/bin/swaybg -c 000000 -i "$SPLASH_DIR/$image" -m fit 9>&- &
    new=$!
    # Let the new background begin rendering before releasing the previous one.
    sleep 0.2
    if ! kill -0 "$new" 2>/dev/null; then
        wait "$new" 2>/dev/null || true
        log "ERROR: splash process failed: $image"
        return 1
    fi
    splash_pid=$new
    current_splash=$image
    stop_child "$old" 2
    log "Displaying splash: $image"
}
http_ready() {
    local code
    code=$(/usr/bin/curl --noproxy '*' --silent --max-time "$HttpTimeoutSec" \
        --output /dev/null --write-out '%{http_code}' "$SHINY_URL") &&
        [[ "$code" == 200 ]]
}
invocation_id() {
    local id
    id=$(systemctl show "$SERVICE" -p InvocationID --value 2>/dev/null) || return 1
    [[ "$id" =~ ^[[:xdigit:]]{32}$ && "$id" != 00000000000000000000000000000000 ]] || return 1
    printf '%s\n' "$id"
}
start_wait=$SECONDS
update_splash() {
    local elapsed=$((SECONDS-start_wait))
    if ((elapsed >= OutOfServiceThresholdSec)); then
        show_splash MotusKioskUnavailable.png
    elif ((elapsed >= ExtendedLoadingThresholdSec)); then
        show_splash MotusKioskConnecting.png
    fi
}
browser_exited() {
    local status
    wait "$browser_pid"
    status=$?
    browser_pid=
    log "OpenKiosk exit status: $status"
    if ((status == 0)); then
        log "Normal exit; restoring desktop"
        stop_splash
        /usr/bin/lwrespawn /usr/bin/pcmanfm-pi 9>&- &
        /usr/bin/lwrespawn /usr/bin/wf-panel-pi 9>&- &
        exit 0
    fi
    log "Abnormal exit; initiating browser recovery"
}

log "RPi5 OpenKiosk supervisor v022 started"
log "Startup configuration: interval=${HttpCheckIntervalSec}s timeout=${HttpTimeoutSec}s extended=${ExtendedLoadingThresholdSec}s unavailable=${OutOfServiceThresholdSec}s browser-restart=${BrowserRestartDelaySec}s failures=$ConsecutiveHttpFailures monitor-invocation=$MonitorShinyInvocationID"
show_splash MotusKioskLoading.png

while true; do
    log "Waiting for Shiny HTTP readiness"
    while true; do
        before=$(invocation_id) || before=
        if http_ready; then
            shiny_id=$(invocation_id) || shiny_id=
            # Avoid launching across a service restart detected during the probe.
            if [[ "$MonitorShinyInvocationID" == false || "$before" == "$shiny_id" ]]; then
                break
            fi
        fi
        update_splash
        sleep "$HttpCheckIntervalSec"
    done
    log "Shiny ready after $((SECONDS-start_wait))s; HTTP 200; InvocationID=${shiny_id:-unknown}"
    log "Starting OpenKiosk"
    "$BROWSER" 9>&- &
    browser_pid=$!
    failures=0
    while true; do
        sleep "$HttpCheckIntervalSec"
        if ! kill -0 "$browser_pid" 2>/dev/null; then
            browser_exited
            break
        fi

        now=$(invocation_id) || now=
        if [[ "$MonitorShinyInvocationID" == true && -n "$now" && -n "$shiny_id" && "$now" != "$shiny_id" ]]; then
            log "Shiny InvocationID changed; initiating browser recovery"
        elif http_ready; then
            failures=0
            [[ -n "$shiny_id" ]] || shiny_id=$now
            continue
        else
            ((failures+=1))
            log "Shiny HTTP failure $failures/$ConsecutiveHttpFailures"
            ((failures >= ConsecutiveHttpFailures)) || continue
            log "Shiny unavailable; initiating browser recovery"
        fi
        # Do not restart a browser that has already exited normally.
        if ! kill -0 "$browser_pid" 2>/dev/null; then
            browser_exited
            break
        fi
        show_splash MotusKioskConnecting.png
        stop_browser
        break
    done
    start_wait=$SECONDS
    show_splash MotusKioskConnecting.png
    log "Waiting $BrowserRestartDelaySec seconds before recovery"
    for ((i=0; i<BrowserRestartDelaySec; i++)); do
        update_splash
        sleep 1
    done
done
