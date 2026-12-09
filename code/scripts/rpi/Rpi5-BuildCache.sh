#!/bin/bash
# Rpi5-BuildCache.sh — v1.3, 2026-12-08
# Install in the project code/scripts/rpi/ subdirectory. Run as the kiosk account.
# All output goes to journald.
set -u
export PATH=/usr/local/bin:/usr/bin:/bin
export R_LIBS_SITE=/opt/motus/R-library${R_LIBS_SITE:+:$R_LIBS_SITE}
RSCRIPT_FILE=code/modules/BuildCache.R
RSCRIPT_EXE=/usr/bin/Rscript
LOG_TAG=motus-buildcache

# Re-execute under systemd-cat to capture both output streams and exit status.
if [[ ${1:-} != --journal ]]; then
    exec /usr/bin/systemd-cat --identifier="$LOG_TAG" --level-prefix=false /bin/bash "$0" --journal
fi

fail() { echo "ERROR: $*"; exit 1; }
KIOSK_USER="$(id -un)" || fail 'Cannot determine executing user'
[[ $(id -u) != 0 ]] || fail 'Do not run as root; use the kiosk account.'
PASSWD_ENTRY="$(getent passwd "$KIOSK_USER")" || fail 'Cannot resolve kiosk account'
HOME="$(cut -d: -f6 <<< "$PASSWD_ENTRY")"
[[ -n "$HOME" && -d "$HOME" && -w "$HOME" ]] || fail 'Invalid or inaccessible home directory'
export HOME
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)" || fail 'Cannot resolve script directory'
[[ $SCRIPT_DIR == */code/scripts/rpi ]] || fail "Install this script in code/scripts/rpi/: $SCRIPT_DIR"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/../../.." && pwd -P)" || fail 'Cannot resolve project directory'
[[ -O "$PROJECT_DIR" ]] || fail "Run as the owner of the kiosk project: $PROJECT_DIR"
cd "$PROJECT_DIR" || fail "Cannot enter $PROJECT_DIR"
[[ -r startup.cfg ]] || fail 'Cannot read startup.cfg'
[[ -r "$RSCRIPT_FILE" ]] || fail "Cannot read $RSCRIPT_FILE"
[[ -x "$RSCRIPT_EXE" ]] || fail "Cannot execute $RSCRIPT_EXE"

# Lock file is outside the repository and is reused, not deleted.
LOCK_DIR="$HOME/.cache/motus"
mkdir -p "$LOCK_DIR" || fail 'Cannot create lock directory'
exec 9>"$LOCK_DIR/buildcache.lock" || fail 'Cannot open lock file'
/usr/bin/flock -n -E 75 9
lock_rc=$?
if (( lock_rc == 75 )); then
    echo 'WARNING: Another scheduled/manual wrapper instance is running; skipping.'
    exit 75
elif (( lock_rc != 0 )); then
    fail "flock failed (exit $lock_rc)"
fi

SECONDS=0
echo "START: BuildCache at $(date --iso-8601=seconds)"
echo "User: $(id -un); working directory: $PWD"
"$RSCRIPT_EXE" "$RSCRIPT_FILE"
rc=$?
if (( rc == 0 )); then
    echo 'SUCCESS: Rscript exited with status 0.'
else
    echo "ERROR: Rscript exited with status $rc."
fi
echo "END: $(date --iso-8601=seconds); elapsed seconds: $SECONDS; exit status: $rc"
exit "$rc"
