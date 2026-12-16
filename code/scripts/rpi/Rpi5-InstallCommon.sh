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
motus_valid_kiosk_name(){
    local LC_ALL=C
    [[ $1 =~ ^[A-Za-z0-9_-]{4,12}$ ]]
}
# Common unquoted ASCII mailbox format, safe in the application's key=value config.
# This is a format check, not an RFC-complete parser or delivery check.
motus_valid_email(){
    local LC_ALL=C localpart domain label
    local regex='^[A-Za-z0-9._+%-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
    [[ ${#1} -le 254 && $1 =~ $regex ]] || return 1
    localpart=${1%@*}; domain=${1#*@}
    [[ ${#localpart} -le 64 && $localpart != .* && $localpart != *. && $localpart != *..* ]] || return 1
    while :; do
        label=${domain%%.*}
        [[ ${#label} -le 63 && $label != -* && $label != *- ]] || return 1
        [[ $domain == *.* ]] || break
        domain=${domain#*.}
    done
    [[ $label =~ ^[A-Za-z]{2,63}$ || $label =~ ^xn--[A-Za-z0-9-]+$ ]]
}
motus_prompt_kiosk_identity(){
    local confirmation
    printf '\nEnter a name for this MOTUS KIOSK.\n'
    echo 'Use 4 to 12 ASCII letters (A-Z, a-z), digits (0-9), hyphens or underscores.'
    echo 'No spaces. Capitalization is preserved.'
    while :; do
        IFS= read -r -p 'Kiosk name: ' KIOSK_NAME || return 1
        motus_valid_kiosk_name "$KIOSK_NAME" && break
        echo 'Invalid kiosk name. Please try again.'
    done
    printf '\nMOTUS KIOSK Administrator Contact\n'
    echo 'Motus.org requires an administrator contact email address.'
    echo 'It will only be used to contact you if there is a need to communicate with you about your kiosk.'
    while :; do
        IFS= read -r -p 'Administrator email address: ' KIOSK_ADMIN_EMAIL || return 1
        IFS= read -r -p 'Re-enter administrator email address: ' confirmation || return 1
        if ! motus_valid_email "$KIOSK_ADMIN_EMAIL"; then
            echo 'Invalid email format. Please try again.'
        elif [[ $KIOSK_ADMIN_EMAIL != "$confirmation" ]]; then
            echo 'Email addresses do not match. Please try again.'
        else
            echo 'Administrator email address accepted.'
            return 0
        fi
    done
}
motus_require_kiosk_identity(){
    motus_valid_kiosk_name "${KIOSK_NAME:-}" && motus_valid_email "${KIOSK_ADMIN_EMAIL:-}" || {
        motus_error 'Missing kiosk identity. v022 requires fresh account setup; existing installations are not migrated automatically.'; return 1; }
}
motus_read_config(){
    local line
    local -a lines
    KIOSK_NAME= KIOSK_ADMIN_EMAIL=
    motus_secure_path /etc/motus-kiosk dir && motus_secure_path /etc/motus-kiosk/install.conf file || {
        motus_error 'Missing or unsafe installation configuration; run Rpi5-SetupKioskAccount.sh first.'; return 1; }
    mapfile -t lines < /etc/motus-kiosk/install.conf || return 1
    [[ ${#lines[@]} == 1 || ${#lines[@]} == 3 ]] || { motus_error 'Invalid install.conf field count'; return 1; }
    line=${lines[0]}
    [[ $line == KIOSK_USER=* ]] || { motus_error 'Invalid install.conf'; return 1; }
    KIOSK_USER=${line#KIOSK_USER=}
    motus_valid_name "$KIOSK_USER" || { motus_error 'Invalid configured kiosk username'; return 1; }
    # Legacy one-line configuration remains readable by existing maintenance scripts.
    if [[ ${#lines[@]} == 3 ]]; then
        [[ ${lines[1]} == KIOSK_NAME=* && ${lines[2]} == KIOSK_ADMIN_EMAIL=* ]] || { motus_error 'Invalid install.conf fields'; return 1; }
        KIOSK_NAME=${lines[1]#KIOSK_NAME=}
        KIOSK_ADMIN_EMAIL=${lines[2]#KIOSK_ADMIN_EMAIL=}
        motus_require_kiosk_identity || return 1
    fi
    return 0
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
        motus_error 'Use the admin-owned Git checkout (see Installation Guide v036), not an extracted archive.'; return 1; }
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
        motus_error 'Kiosk Git checkout missing; complete section 2 of Installation Guide v036.'; return 1; }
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
