#!/bin/bash
# v019: run as admin from the trusted Git checkout to select identity and clone the kiosk application.
set -Eeuo pipefail
SECONDS=0
STEP='account setup'
die(){ printf 'ERROR [%s]: %s\nInstallation stopped; do not run the system update phase.\n' "$STEP" "$*" >&2; exit 1; }
trap 'die "Unexpected failure at line $LINENO (exit $?). Review the output above."' ERR
trap 'printf "Elapsed: %s seconds (exit %s).\n" "$SECONDS" "$?"' EXIT
[[ $(id -un) == admin ]] || { echo 'Run as admin, without sudo.' >&2; exit 1; }
(( $# <= 1 )) || { echo "Usage: bash $0 [kiosk-username]" >&2; exit 2; }
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$DIR/Rpi5-InstallCommon.sh"
revision=$(motus_admin_checkout_revision "$DIR") || exit 1
printf 'Installer Git revision: %s\n' "$revision"
requested=${1:-}
if [[ -e /etc/motus-kiosk/install.conf || -L /etc/motus-kiosk/install.conf ]]; then
    motus_load_config
    motus_require_kiosk_identity
    [[ -z $requested || $requested == "$KIOSK_USER" ]] || { echo 'Existing configured account differs. Automatic account migration is not supported.' >&2; exit 1; }
else
    if [[ -z $requested ]]; then
        read -r -p 'Kiosk username [MOTUS_USER]: ' requested
        requested=${requested:-MOTUS_USER}
    fi
    motus_valid_name "$requested" || { echo 'Invalid kiosk username.' >&2; exit 1; }
    KIOSK_USER=$requested
    [[ -t 0 ]] || { echo 'Kiosk identity setup requires an interactive terminal.' >&2; exit 1; }
    motus_prompt_kiosk_identity || { echo 'Kiosk identity input cancelled.' >&2; exit 1; }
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
    printf 'KIOSK_USER=%s\nKIOSK_NAME=%s\nKIOSK_ADMIN_EMAIL=%s\n' "$KIOSK_USER" "$KIOSK_NAME" "$KIOSK_ADMIN_EMAIL" | sudo bash -c 'umask 022; set -C; cat > /etc/motus-kiosk/install.conf'
    motus_load_config
fi
sudo install -d -o root -g root -m 0755 /usr/local/lib/motus-kiosk
sudo install -o root -g root -m 0644 "$DIR/Rpi5-InstallCommon.sh" /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
printf 'Kiosk account: %s\nHome: %s\nPrimary group: %s\nProject: %s\n' "$KIOSK_USER" "$KIOSK_HOME" "$KIOSK_GROUP" "$APP_DIR"
printf 'Kiosk name: %s\n' "$KIOSK_NAME"
printf 'Account and kiosk identity saved. Prepare will set the password and sudo membership.\n'

STEP='application checkout'
printf '\n==> %s\n' "$STEP"
sudo -v || die 'Cannot obtain sudo authorization.'
# A rerun may resume account setup, but never overwrites an existing application.
if sudo -H -u "$KIOSK_USER" test -e "$APP_DIR" || sudo -H -u "$KIOSK_USER" test -L "$APP_DIR"; then
    die "Application destination already exists: $APP_DIR. Review it manually; no clone or overwrite attempted. If the checkout is complete, verify its revision and ACLs using Section 2.3."
fi
sudo -H -u "$KIOSK_USER" mkdir -p -- "$KIOSK_HOME/Projects" || die 'Cannot create kiosk Projects directory.'
sudo -H -u "$KIOSK_USER" test ! -L "$KIOSK_HOME/Projects" || die 'Kiosk Projects directory is a symlink.'
sudo -H -u "$KIOSK_USER" mkdir -- "$APP_DIR" || die 'Cannot reserve application destination; inspect existing files.'
sudo -H -u "$KIOSK_USER" git clone --branch main https://github.com/rschramm9/MOTUS_KIOSK.git "$APP_DIR" || die "Application clone failed. Inspect $APP_DIR and Git errors; no automatic cleanup."
actual=$(sudo -H -u "$KIOSK_USER" git -C "$APP_DIR" rev-parse --verify HEAD) || die 'Cannot read application Git revision.'
[[ $actual == "$revision" ]] || die "Git revision mismatch: admin=$revision kiosk=$actual. Main may have moved; review both checkouts before continuing."
[[ $(sudo stat -c %u -- "$APP_DIR") == "$(id -u "$KIOSK_USER")" ]] || die 'Application checkout is not owned by kiosk account.'
for f in global.R server.R ui.R kiosks/DEFAULT/kiosk.cfg; do
    sudo -H -u "$KIOSK_USER" test -r "$APP_DIR/$f" || die "Application file missing or unreadable: $f"
done
status=$(sudo -H -u "$KIOSK_USER" git -C "$APP_DIR" status --porcelain --untracked-files=all) || die 'Cannot inspect application Git status.'
[[ -z $status ]] || die 'Application working tree is not clean.'
STEP='application permissions and revision verification'
sudo setfacl -m u:admin:--x "$KIOSK_HOME" "$KIOSK_HOME/Projects" || die 'Cannot grant admin traversal access.'
sudo setfacl -R -m u:admin:rX "$APP_DIR" || die 'Cannot grant admin read access to application.'
[[ -r $APP_DIR/global.R && -x $APP_DIR ]] || die 'Admin cannot access application after ACL setup.'
motus_check_install_revision "$DIR" || die 'Final revision verification failed.'
printf '\nACCOUNT AND APPLICATION SETUP SUCCESS\nNEXT: bash Rpi5-InstallSystem.sh update\n'
