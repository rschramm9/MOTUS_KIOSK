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
