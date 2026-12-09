#!/bin/bash
# v016: run as admin from the trusted Git checkout before cloning the kiosk application.
set -Eeuo pipefail
[[ $(id -un) == admin ]] || { echo 'Run as admin, without sudo.' >&2; exit 1; }
(( $# <= 1 )) || { echo "Usage: bash $0 [kiosk-username]" >&2; exit 2; }
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$DIR/Rpi5-InstallCommon.sh"
revision=$(motus_admin_checkout_revision "$DIR") || exit 1
printf 'Installer Git revision: %s\n' "$revision"
requested=${1:-}
if [[ -e /etc/motus-kiosk/install.conf || -L /etc/motus-kiosk/install.conf ]]; then
    motus_load_config
    [[ -z $requested || $requested == "$KIOSK_USER" ]] || { echo 'Existing configured account differs. Automatic account migration is not supported.' >&2; exit 1; }
else
    if [[ -z $requested ]]; then
        read -r -p 'Kiosk username [MOTUS_USER]: ' requested
        requested=${requested:-MOTUS_USER}
    fi
    motus_valid_name "$requested" || { echo 'Invalid kiosk username.' >&2; exit 1; }
    KIOSK_USER=$requested
    # Refuse to select a different account if Shiny is already configured.
    if [[ -f /etc/systemd/system/motus-shiny.service ]]; then
        existing=$(systemctl show motus-shiny.service -p User --value)
        [[ $existing == "$KIOSK_USER" ]] || { echo 'Existing Shiny service belongs to a different account; migration is not supported.' >&2; exit 1; }
    fi
    sudo -v
    if ! getent passwd "$KIOSK_USER" >/dev/null; then
        sudo useradd -m -s /bin/bash -- "$KIOSK_USER"
    fi
    motus_resolve_account
    sudo -u "$KIOSK_USER" test -d "$KIOSK_HOME"
    [[ $(sudo stat -c %u -- "$KIOSK_HOME") == "$(id -u "$KIOSK_USER")" ]] || { echo 'Kiosk home is not owned by the selected account.' >&2; exit 1; }
    if [[ -e /etc/motus-kiosk || -L /etc/motus-kiosk ]]; then
        motus_secure_path /etc/motus-kiosk dir || { echo 'Unsafe configuration directory.' >&2; exit 1; }
    else
        sudo install -d -o root -g root -m 0755 /etc/motus-kiosk
    fi
    # noclobber prevents replacing a pre-existing selection.
    printf 'KIOSK_USER=%s\n' "$KIOSK_USER" | sudo bash -c 'umask 022; set -C; cat > /etc/motus-kiosk/install.conf'
    motus_load_config
fi
sudo install -d -o root -g root -m 0755 /usr/local/lib/motus-kiosk
sudo install -o root -g root -m 0644 "$DIR/Rpi5-InstallCommon.sh" /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
printf 'Kiosk account: %s\nHome: %s\nPrimary group: %s\nProject: %s\n' "$KIOSK_USER" "$KIOSK_HOME" "$KIOSK_GROUP" "$APP_DIR"
printf 'Account selection saved. Prepare will set the password and sudo membership.\n'
