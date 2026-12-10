#!/bin/bash
# Shared MOTUS account configuration. Source only trusted copies of this helper.
# install.conf is data, never evaluated as shell code.
motus_error(){ printf 'ERROR: %s\n' "$*" >&2; return 1; }
motus_valid_name(){ [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_-]{0,31}$ && $1 != admin && $1 != root ]]; }
motus_secure_path(){
    local p=$1 kind=$2 mode owner
    [[ ! -L $p ]] || { motus_error "Symlink not allowed: $p"; return 1; }
    if [[ $kind == dir ]]; then [[ -d $p ]] || return 1; else [[ -f $p ]] || return 1; fi
    owner=$(stat -c %u -- "$p") || return 1
    mode=$(stat -c %a -- "$p") || return 1
    [[ $owner == 0 && $mode =~ ^[0-7]+$ ]] && (( (8#$mode & 0022) == 0 ))
}
motus_read_config(){
    local line
    motus_secure_path /etc/motus-kiosk dir && motus_secure_path /etc/motus-kiosk/install.conf file || {
        motus_error 'Missing or unsafe installation configuration; run Rpi5-SetupKioskAccount.sh first.'; return 1; }
    line=$(cat /etc/motus-kiosk/install.conf) || return 1
    [[ $line == KIOSK_USER=* ]] || { motus_error 'Invalid install.conf'; return 1; }
    KIOSK_USER=${line#KIOSK_USER=}
    motus_valid_name "$KIOSK_USER" || { motus_error 'Invalid configured kiosk username'; return 1; }
}
motus_resolve_account(){
    local entry name pw uid gid gecos shell admin_home
    motus_valid_name "$KIOSK_USER" || { motus_error 'Invalid kiosk username'; return 1; }
    entry=$(getent passwd "$KIOSK_USER") || { motus_error "Missing account: $KIOSK_USER"; return 1; }
    IFS=: read -r name pw uid gid gecos KIOSK_HOME shell <<< "$entry"
    [[ $name == "$KIOSK_USER" && $uid =~ ^[0-9]+$ ]] && (( uid >= 1000 && uid < 65534 )) || { motus_error 'Expected an ordinary kiosk account'; return 1; }
    # Restrict paths to characters safe in systemd, desktop entries and startup.cfg.
    [[ $KIOSK_HOME =~ ^/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$ && $KIOSK_HOME != /root && $KIOSK_HOME != /home/admin && $KIOSK_HOME != */../* && $KIOSK_HOME != */.. && $KIOSK_HOME != */./* && $KIOSK_HOME != */. ]] || { motus_error "Unsupported kiosk home path: $KIOSK_HOME"; return 1; }
    admin_home=$(getent passwd admin | cut -d: -f6) || return 1
    [[ -n $admin_home && $KIOSK_HOME != "$admin_home" ]] || { motus_error 'Kiosk must have a distinct home directory'; return 1; }
    KIOSK_GROUP=$(id -gn "$KIOSK_USER") || return 1
    [[ $KIOSK_GROUP =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || { motus_error 'Unsupported primary group name'; return 1; }
    APP_DIR="$KIOSK_HOME/Projects/MOTUS_KIOSK"
    KIOSKS_DIR="$KIOSK_HOME/Documents/kiosks"
    ADMIN_USER=admin
}
motus_load_config(){ motus_read_config && motus_resolve_account; }

# Installation preflight: call as admin from the trusted sparse/full Git checkout.
# This is an accidental-misuse check, not a security boundary against a privileged user.
motus_admin_checkout_revision(){
    local dir repo revision status mode
    dir=$(cd -- "$1" && pwd -P) || { motus_error 'Installer directory not accessible'; return 1; }
    repo=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || {
        motus_error 'Use the admin-owned Git checkout (see Installation Guide v031), not an extracted archive.'; return 1; }
    [[ $dir == "$repo/code/scripts/rpi" && -O $repo && -O $dir ]] || {
        motus_error 'Expected the admin-owned Git checkout at code/scripts/rpi.'; return 1; }
    mode=$(stat -c %a -- "$repo") || return 1
    [[ $mode == 700 ]] || { motus_error "Protect the admin checkout: chmod 700 '$repo'"; return 1; }
    status=$(git -C "$repo" status --porcelain --untracked-files=all -- code/scripts/rpi) || return 1
    [[ -z $status ]] || { motus_error 'Admin installer files differ from Git; review and commit changes before installing.'; return 1; }
    revision=$(git -C "$repo" rev-parse --verify HEAD) || return 1
    printf '%s\n' "$revision"
}
motus_check_install_revision(){
    local admin_revision kiosk_revision status
    admin_revision=$(motus_admin_checkout_revision "$1") || return 1
    kiosk_revision=$(sudo -H -u "$KIOSK_USER" git -C "$APP_DIR" rev-parse --verify HEAD) || {
        motus_error 'Kiosk Git checkout missing; complete section 2 of Installation Guide v031.'; return 1; }
    [[ $admin_revision == "$kiosk_revision" ]] || {
        motus_error "Git revision mismatch: admin=$admin_revision kiosk=$kiosk_revision. Review both before continuing."; return 1; }
    status=$(sudo -H -u "$KIOSK_USER" git -C "$APP_DIR" status --porcelain --untracked-files=all -- code/scripts/rpi) || return 1
    [[ -z $status ]] || { motus_error 'Kiosk installer directory has uncommitted changes; review before installing.'; return 1; }
    printf 'Installer and application Git revision: %s\n' "$admin_revision"
}

# LightDM writes --show-config to stderr on Raspberry Pi OS Trixie.
motus_verify_lightdm(){
    local expected=$1 effective key value
    effective=$(sudo lightdm --show-config 2>&1) || {
        printf '%s\n' "$effective" >&2; motus_error 'LightDM configuration query failed; do not reboot.'; return 1; }
    printf '%s\n' "$effective"
    for key in autologin-user autologin-user-timeout autologin-session; do
        value=$(printf '%s\n' "$effective" | sed -nE "s/^[[:space:]]*[A-Z][[:space:]]+${key}=([^[:space:]]+)[[:space:]]*$/\\1/p" | sort -u)
        case $key in
            autologin-user) [[ $value == "$expected" ]] ;;
            autologin-user-timeout) [[ $value == 0 ]] ;;
            autologin-session) [[ $value == rpd-labwc ]] ;;
        esac || { motus_error "Unexpected effective LightDM $key='$value'; do not reboot."; return 1; }
    done
    printf 'LightDM effective autologin verified: %s / rpd-labwc / timeout 0\n' "$expected"
}

# Inspect the locally installed menu: S3 is Always Off in current upstream,
# but never assume a numeric choice from a different release.
motus_osk_off_choice(){
    sed -n '/^do_squeekboard[[:space:]]*()/,/^}/p' "$1" |
      sed -nE 's/.*"(S[0-9]+)[[:space:]]+Always Off"[[:space:]]+"On-screen keyboard disabled".*/\1/p' | sort -u
}
