#!/usr/bin/env bash
# v022 — standalone fresh-card bootstrap; review before executing as admin.
set -Eeuo pipefail
SECONDS=0
STEP='initial checks'
DEST="$HOME/Projects/MOTUS_KIOSK"
REPO=https://github.com/rschramm9/MOTUS_KIOSK.git
fail(){ printf '\nERROR [%s]: %s\nInstallation stopped. Do not proceed to Section 2.2.\n' "$STEP" "$*" >&2; exit 1; }
trap 'fail "Unexpected failure at line $LINENO (exit $?). Review the command output above."' ERR
trap 'rc=$?; printf "Elapsed: %s seconds (exit %s).\n" "$SECONDS" "$rc"; if (( rc != 0 )) && [[ -e $DEST || -L $DEST ]]; then printf "Inspect existing destination: %s. No automatic cleanup performed.\n" "$DEST" >&2; fi' EXIT
step(){ STEP=$1; printf '\n==> %s\n' "$STEP"; }
[[ $(id -un) == admin && $(id -u) != 0 ]] || fail 'Run as admin, without sudo.'
[[ $(uname -m) == aarch64 ]] || fail 'Expected ARM64 (aarch64).'
[[ -r /proc/device-tree/model ]] || fail 'Cannot identify Raspberry Pi hardware.'
[[ $(tr -d '\0' </proc/device-tree/model) == Raspberry\ Pi\ 5* ]] || fail 'Expected Raspberry Pi 5.'
[[ -r /etc/os-release ]] || fail 'Cannot identify operating system.'
[[ $(. /etc/os-release; printf "%s" "${VERSION_CODENAME:-}") == trixie ]] || fail 'Expected Debian 13 / Raspberry Pi OS Trixie.'
[[ ! -e $DEST && ! -L $DEST ]] || fail "Destination already exists: $DEST. Inspect it; do not overwrite existing work."
[[ ! -L $HOME/Projects ]] || fail 'Projects is a symbolic link; inspect manually.'
for cmd in sudo apt-get systemctl stat; do command -v "$cmd" >/dev/null || fail "Missing command: $cmd"; done
step 'Approve bootstrap'
read -r -p 'Install bootstrap dependencies and clone the trusted installer? Yes/No: ' answer || fail 'Input cancelled.'
case ${answer,,} in yes|y) ;; *) fail 'Bootstrap not approved; no installation changes made.';; esac
sudo -v || fail 'Cannot obtain sudo authorization.'
step 'Refresh APT package metadata'
sudo apt-get -o APT::Update::Error-Mode=any update || fail 'APT update failed. Check network, repository errors or package-manager locks; never delete lock files.'
step 'Install bootstrap dependencies'
sudo apt-get install -y git curl acl avahi-daemon || fail 'Dependency installation failed. Review APT output and resolve errors before retrying.'
for cmd in git curl setfacl getfacl; do command -v "$cmd" >/dev/null || fail "Required command unavailable after installation: $cmd"; done
for pkg in git curl acl avahi-daemon; do
 [[ $(dpkg-query -W -f='${Status}' "$pkg") == 'install ok installed' ]] || fail "Package not fully installed: $pkg"
done
step 'Enable and verify Avahi'
sudo systemctl enable --now avahi-daemon || fail 'Avahi enable/start failed. Inspect systemctl status avahi-daemon and journalctl -u avahi-daemon.'
systemctl is-enabled --quiet avahi-daemon || fail 'Avahi is not enabled.'
systemctl is-active --quiet avahi-daemon || fail 'Avahi is not active.'
step 'Create protected admin sparse checkout'
umask 077
mkdir -p -- "$HOME/Projects" || fail 'Cannot create Projects directory.'
[[ -O $HOME/Projects && ! -L $HOME/Projects ]] || fail 'Projects must be an admin-owned directory.'
[[ ! -e $DEST && ! -L $DEST ]] || fail "Destination appeared: $DEST. Refusing to overwrite."
# Reserve destination atomically; preserve it on failure for inspection.
mkdir -m 700 -- "$DEST" || fail 'Cannot reserve checkout destination.'
git clone --branch main --filter=blob:none --sparse "$REPO" "$DEST" || fail 'Git clone failed. Check GitHub connectivity, disk space and Git errors above.'
chmod 700 -- "$DEST" || fail 'Cannot set repository permissions to 700.'
git -C "$DEST" sparse-checkout set code/scripts/rpi || fail 'Sparse checkout failed. Inspect Git output.'
step 'Verify checkout'
[[ -O $DEST && $(stat -c %a -- "$DEST") == 700 ]] || fail 'Repository ownership or permissions incorrect.'
[[ $(git -C "$DEST" rev-parse --show-toplevel) == "$DEST" ]] || fail 'Unexpected repository root.'
[[ $(git -C "$DEST" config --get core.sparseCheckout) == true ]] || fail 'Sparse checkout not enabled.'
[[ $(git -C "$DEST" sparse-checkout list) == code/scripts/rpi ]] || fail 'Unexpected sparse checkout paths.'
[[ $(git -C "$DEST" remote get-url origin) == "$REPO" ]] || fail 'Unexpected Git origin.'
[[ $(git -C "$DEST" branch --show-current) == main ]] || fail 'Unexpected Git branch.'
DIR="$DEST/code/scripts/rpi"
[[ -d $DIR && -O $DIR && ! -L $DIR ]] || fail 'Installer directory missing or not admin-owned.'
for name in Rpi5-Bootstrap.sh Rpi5-SetupKioskAccount.sh Rpi5-InstallCommon.sh Rpi5-InstallSystem.sh Rpi5-InstallDesktop.sh Rpi5-OpenKiosk.cfg Rpi5-SecureKioskDesktop.sh Rpi5-PatchOpenKioskStatusPanel.sh Rpi5-BuildCache.sh Rpi5-ValidateDevelopment.py Rpi5-KioskAutostart.sh Rpi5-LabwcAutostart.sh Rpi5-ValidateSupervisor.py Rpi5-ConfigureAutostart.py MotusKioskLoading.png MotusKioskConnecting.png MotusKioskUnavailable.png Rpi5-Startup.conf; do
 [[ -f $DIR/$name && -r $DIR/$name && -O $DIR/$name && ! -L $DIR/$name ]] || fail "Required installer file missing or unsafe: $name. Ensure v022 has been committed to GitHub."
done
status=$(git -C "$DEST" status --porcelain --untracked-files=all) || fail 'Cannot check Git status.'
[[ -z $status ]] || fail 'Working tree is not clean.'
revision=$(git -C "$DEST" rev-parse --verify HEAD) || fail 'Cannot resolve Git commit.'
[[ $revision =~ ^[0-9a-f]{40}$ ]] || fail 'Invalid full Git commit ID.'
# Ensure the downloaded bootstrap and approved checkout are the same version.
cmp -s -- "${BASH_SOURCE[0]}" "$DIR/Rpi5-Bootstrap.sh" || fail 'Downloaded bootstrap differs from the checked-out version. Review the revisions before proceeding.'
ls -l "$DIR"/Rpi5-*.sh "$DIR/Rpi5-OpenKiosk.cfg" || fail 'Cannot list installer files.'
printf '\nBOOTSTRAP SUCCESS\nUser: admin\nHardware: Raspberry Pi 5\nOS: Trixie / ARM64\nDependencies and Avahi: PASS\nSparse checkout, ownership, permissions: PASS\nGit working tree: CLEAN\nGit commit: %s\nRecord the commit ID and review the installer before granting sudo access.\nNEXT (Section 2.2):\ncd "%s"\nbash Rpi5-SetupKioskAccount.sh\n' "$revision" "$DIR"
