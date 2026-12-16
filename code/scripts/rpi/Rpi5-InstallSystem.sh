#!/usr/bin/env bash
# MOTUS_KIOSK Raspberry Pi OS Trixie installer — v022 pre-release
# Run from the admin-owned Git checkout, code/scripts/rpi: bash Rpi5-InstallSystem.sh update|prepare|activate
set -Eeuo pipefail

MODE=${1:-}
ADMIN_NAME=admin
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$SCRIPT_DIR/Rpi5-InstallCommon.sh"
motus_load_config || exit 1
motus_require_kiosk_identity || exit 1
USER_NAME=$KIOSK_USER
LIB_DIR=/opt/motus/R-library
DEB_RSTUDIO=rstudio-2026.09.1-185-arm64.deb
URL_RSTUDIO="https://dl.dailies.rstudio.com/electron/jammy/arm64/$DEB_RSTUDIO"
DEB_KIOSK=OpenKiosk115.20.0-2025-02-16-aarch64.deb
URL_KIOSK="https://www.mozdevgroup.com/dropbox/okcd/115/release/$DEB_KIOSK"

log(){ printf '\n==> %s\n' "$*"; }
die(){ echo "ERROR: $*" >&2; exit 1; }
need(){ command -v "$1" >/dev/null || die "Missing command: $1"; }

# Bash SECONDS counts elapsed wall-clock time, including time spent installing packages.
SECONDS=0
finish_report(){
  local result=$1 elapsed=$SECONDS
  if [[ -n ${TMP_RSTUDIO_DIR:-} ]]; then rm -rf -- "$TMP_RSTUDIO_DIR"; fi
  local minutes
  minutes=$(awk -v seconds="$elapsed" 'BEGIN {printf "%.1f", seconds/60}')
  if (( result == 0 )); then
    printf '\nFinished. It took %s minutes to run.\n' "$minutes"
  else
    printf '\nInstallation stopped with exit status %s after %s minutes.\n' "$result" "$minutes" >&2
  fi
}
# Consent before sudo or any installation side effects.
if [[ $MODE == update ]]; then
  echo "System update duration varies with network and package availability. A reboot is required."
elif [[ $MODE == prepare ]]; then
  echo 'The prepare phase takes approximately 18 minutes after system updates (actual time varies).'
else
  echo 'The activate phase takes approximately 1 minute to run (actual time varies).'
fi
read -r -p 'Continue?? Yes/No: ' confirmation || exit 1
case "${confirmation,,}" in
  yes|y) ;;
  no|n) echo 'Cancelled without making changes.'; exit 0 ;;
  *) echo 'Please answer Yes or No. No changes made.'; exit 1 ;;
esac
trap 'finish_report "$?"' EXIT

[[ $MODE == update || $MODE == prepare || $MODE == activate ]] || die "Usage: bash $0 update|prepare|activate"
[[ $(id -un) == "$ADMIN_NAME" ]] || die "Run as $ADMIN_NAME (not root, not $USER_NAME)."
sudo -v
motus_check_install_revision "$SCRIPT_DIR" || exit 1
[[ $(uname -m) == aarch64 ]] || die 'This experiment targets aarch64 Raspberry Pi OS.'
[[ $(tr -d '\0' </proc/device-tree/model) == Raspberry\ Pi\ 5* ]] || die 'Expected Raspberry Pi 5.'
[[ $(. /etc/os-release; echo "$VERSION_CODENAME") == trixie ]] || die 'Expected Trixie.'
STATE=/var/lib/motus-install/system-update-boot-id
BOOT_ID=$(cat /proc/sys/kernel/random/boot_id)
if [[ $MODE != update ]]; then
  sudo test -s "$STATE" || die 'Run the update phase first, then reboot.'
  [[ $(sudo cat "$STATE") != "$BOOT_ID" ]] || die 'Reboot after the update phase before continuing.'
fi
if [[ $MODE != update ]]; then
id "$USER_NAME" >/dev/null 2>&1 || die "Missing $USER_NAME account."
# Test as the owner first: an admin directory-traversal failure is NOT a missing repo.
if ! sudo -H -u "$USER_NAME" test -e "$APP_DIR/.git"; then
  die "Repository not found for $USER_NAME: $APP_DIR. Complete the Git bootstrap in Installation Guide v036 first."
fi
[[ -d /usr/share/wayland-sessions ]] || die 'Expected graphical Raspberry Pi OS installation.'
need curl
fi

backup_once(){
  local src=$1
  if sudo test -f "$src" && ! sudo test -e "$src.pre-motus.bak"; then
    sudo cp -a "$src" "$src.pre-motus.bak"
  fi
}

# kiosk account owns the home tree; admin has full access to existing and newly
# created files. This is intentionally broad for a dedicated kiosk account.
grant_admin_access(){
  need setfacl
  local user_home="$KIOSK_HOME"
  sudo test -d "$user_home" || die "kiosk account home missing: $user_home"
  sudo setfacl -R -m "u:$ADMIN_NAME:rwX" "$user_home"
  sudo find "$user_home" -type d -exec setfacl -m "d:u:$ADMIN_NAME:rwx" {} +
}

configure_kiosk_password(){
  # Password entry is interactive and never echoed, placed in argv, or saved to disk.
  [[ -t 0 ]] || die 'Password setup requires an interactive terminal; rerun prepare from a terminal.'
  echo
  echo 'kiosk account needs a password to administer the kiosk.'
  echo 'You will use it for graphical login after logout, SSH password login'
  echo '(if SSH password authentication is enabled), and sudo commands.'
  echo 'Choose a strong password; do not reuse the hostname as a password.'
  local password confirm
  while :; do
    read -r -s -p 'Enter new kiosk account password: ' password || die 'Password input cancelled.'
    printf '\n'
    read -r -s -p 'Re-enter kiosk account password: ' confirm || die 'Password confirmation cancelled.'
    printf '\n'
    if [[ -z "$password" ]]; then
      echo 'Password cannot be empty. Please try again.'
    elif [[ "$password" != "$confirm" ]]; then
      echo 'Passwords do not match. Please try again.'
    else
      break
    fi
  done
  # Do not include the password in command-line arguments or shell history.
  printf '%s:%s\n' "$USER_NAME" "$password" | sudo chpasswd
  unset password confirm
  sudo usermod -aG sudo "$USER_NAME"
  sudo passwd -S "$USER_NAME" | awk '{print "Password status for " $1 ": " $2}'
  if ! id -nG "$USER_NAME" | tr ' ' '\n' | grep -qx sudo; then
    die 'kiosk account was not added to the sudo group.'
  fi
  log 'kiosk account password and sudo membership configured.'
  echo 'A new graphical or SSH login is required for sudo group membership to take effect.'
}

configure_avahi(){
  log 'Configure IPv4-only multicast DNS (ordinary OS IPv6 remains enabled)'
  backup_once /etc/avahi/avahi-daemon.conf
  sudo python3 - <<'AVAHI_PY'
from pathlib import Path
import re
p = Path('/etc/avahi/avahi-daemon.conf')
s = p.read_text()
for section, settings in [('server', {'use-ipv4':'yes','use-ipv6':'no'}),
                          ('publish', {'publish-aaaa-on-ipv4':'no'})]:
    match = re.search(r'(?m)^\[' + section + r'\][ \t]*$', s)
    if not match:
        s = s.rstrip() + '\n\n[' + section + ']\n'
        match = re.search(r'(?m)^\[' + section + r'\][ \t]*$', s)
    start = match.end()
    next_section = re.search(r'(?m)^\[[^\n]+\][ \t]*$', s[start:])
    end = start + next_section.start() if next_section else len(s)
    body = s[start:end]
    for key, value in settings.items():
        body = re.sub(r'(?m)^[ \t]*#?[ \t]*' + re.escape(key) + r'[ \t]*=.*(?:\n|$)', '', body)
    s = s[:start] + '\n' + ''.join(k+'='+v+'\n' for k,v in settings.items()) + body.lstrip('\n') + s[end:]
p.write_text(s)
AVAHI_PY
  sudo systemctl enable avahi-daemon
  sudo systemctl restart avahi-daemon
  sudo systemctl is-active --quiet avahi-daemon || die 'Avahi failed to start.'
  grep -E '^(use-ipv4|use-ipv6|publish-aaaa-on-ipv4)=' /etc/avahi/avahi-daemon.conf
}

update(){
  log 'Refresh repositories and preview full upgrade'
  sudo apt-get update
  sudo apt-get -s dist-upgrade
  echo 'Review removals and dependency changes. Retain locally modified configuration when prompted unless intentionally replacing it.'
  read -r -p 'Apply the displayed system upgrade? Yes/No: ' answer
  [[ ${answer,,} == yes || ${answer,,} == y ]] || die 'Upgrade not approved.'
  sudo rm -f -- "$STATE"
  sudo apt-get dist-upgrade
  need rpi-eeprom-update
  log 'Check EEPROM; retain the configured firmware channel'
  sudo rpi-eeprom-update
  echo 'If the check reports an available update, choose Yes to stage it. Keep power connected through reboot.'
  read -r -p 'Stage EEPROM update if available? Yes/No: ' answer
  case ${answer,,} in
    yes|y) sudo rpi-eeprom-update -a ;;
    no|n) echo 'EEPROM update not requested.' ;;
    *) die 'Invalid EEPROM choice.' ;;
  esac
  log 'Disable the on-screen keyboard before the planned reboot'
  # Select the disabled option from the installed raspi-config, not a guessed menu number.
  local osk_choice
  if command -v raspi-config >/dev/null && grep -q '^do_squeekboard()\|^do_squeekboard ()' "$(command -v raspi-config)"; then
    # Only accept an unambiguous choice from the on-screen keyboard function itself.
    osk_choice=$(motus_osk_off_choice "$(command -v raspi-config)")
    if [[ $osk_choice =~ ^S[0-9]+$ ]]; then
      backup_once /etc/xdg/autostart/squeekboard.desktop
      backup_once /etc/xdg/labwc-greeter/autostart
      backup_once /usr/share/labwc/autostart
    fi
    if [[ $osk_choice =~ ^S[0-9]+$ ]] && sudo raspi-config nonint do_squeekboard "$osk_choice" && \
       ! sudo test -e /etc/xdg/autostart/squeekboard.desktop; then
      echo 'On-screen keyboard autostart disabled; confirm after reboot.'
    else
      echo 'WARNING: Could not safely select the on-screen keyboard option automatically.'
      echo 'Before reboot, run sudo raspi-config, locate On-screen Keyboard, select Always Off (Disabled); verify after reboot.'
    fi
  else
    echo 'WARNING: On-screen keyboard command unavailable; use the desktop/raspi-config setting if present and verify after reboot.'
  fi
  sudo install -d -o root -g root -m 0755 /var/lib/motus-install
  printf '%s\n' "$BOOT_ID" | sudo tee "$STATE" >/dev/null
  log 'Update phase complete. Reboot manually; then verify uname -a and sudo rpi-eeprom-update.'
  echo 'NEXT: sudo reboot; reconnect as admin; then:'
  echo 'cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi" && bash Rpi5-InstallSystem.sh prepare' 
}

# Configure only a new kiosk, or verify that existing work matches the saved identity.
# Execute as the kiosk owner. The Python code comes from the trusted admin script.
configure_named_kiosk(){
  sudo -H -u "$USER_NAME" python3 - "$1" "$APP_DIR" "$KIOSKS_DIR" "$KIOSK_NAME" "$KIOSK_ADMIN_EMAIL" <<'KIOSK_PY'
from pathlib import Path
import re, shutil, subprocess, sys, tempfile

mode, app, kiosks, name, email = sys.argv[1:]
app, kiosks = Path(app), Path(kiosks)
target = kiosks / name
startup = app / 'startup.cfg'
expected = {'KiosksPath': str(kiosks), 'StartKiosk': name, 'KioskCfgFile': 'kiosk.cfg'}

def exists(p):
    return p.exists() or p.is_symlink()

def regular(p):
    if p.is_symlink() or not p.is_file():
        raise SystemExit(f'ERROR: expected regular configuration file: {p}')

def field_pattern(key):
    return re.compile(r'(?m)^[ \t]*' + re.escape(key) + r'[ \t]*=[^\r\n]*')

def verify_field(p, key, value):
    regular(p)
    matches = field_pattern(key).findall(p.read_text(encoding='utf-8'))
    if len(matches) != 1 or matches[0].strip() != f'{key}="{value}"':
        raise SystemExit(f'ERROR: {p}: {key} missing, duplicated or differs from saved selection. Existing file preserved; inspect manually.')

def verify_kiosk():
    if target.is_symlink() or not target.is_dir():
        raise SystemExit(f'ERROR: expected kiosk directory: {target}')
    verify_field(target / 'kiosk.cfg', 'AdminContact', email)

def verify_startup():
    for key, value in expected.items():
        verify_field(startup, key, value)

if mode not in ('prepare', 'verify'):
    raise SystemExit('ERROR: invalid kiosk configuration mode')
# Refuse conflicting existing files before creating anything.
if exists(startup):
    verify_startup()
elif mode == 'verify':
    raise SystemExit('ERROR: startup.cfg missing; run prepare first.')
if exists(target):
    verify_kiosk()
elif mode == 'verify':
    raise SystemExit('ERROR: named kiosk missing; run prepare first.')
else:
    if kiosks.is_symlink():
        raise SystemExit('ERROR: kiosk parent directory is a symlink; inspect manually.')
    kiosks.mkdir(parents=True, exist_ok=True)
    # A failed clone or edit never publishes a partially configured named kiosk.
    with tempfile.TemporaryDirectory(prefix='.motus-init-', dir=kiosks) as tmp:
        staged = Path(tmp) / 'kiosk'
        subprocess.run(['cp', '-a', '--', str(app / 'kiosks' / 'DEFAULT'), str(staged)], check=True)
        cfg = staged / 'kiosk.cfg'
        regular(cfg)
        # Preserve original line endings, encoding and other configuration lines.
        with cfg.open('r', encoding='utf-8', newline='') as f:
            data = f.read()
        pattern = field_pattern('AdminContact')
        matches = pattern.findall(data)
        if len(matches) != 1 or matches[0].strip() != 'AdminContact="your_email@your_email.com"':
            raise SystemExit('ERROR: DEFAULT kiosk.cfg must contain exactly one expected AdminContact placeholder.')
        updated = pattern.sub(lambda _: f'AdminContact="{email}"', data)
        with cfg.open('w', encoding='utf-8', newline='') as f:
            f.write(updated)
        verify_field(cfg, 'AdminContact', email)
        # GNU mv: do not overwrite any target that appears during staging.
        subprocess.run(['mv', '-T', '-n', '--', str(staged), str(target)], check=True)
        if staged.exists():
            raise SystemExit('ERROR: named kiosk appeared during staging; existing directory preserved.')
    print(f'Created named kiosk: {target}')
if not exists(startup):
    # Exclusive creation prevents replacement of any existing startup.cfg.
    with startup.open('x', encoding='utf-8') as f:
        for key, value in expected.items():
            f.write(f'{key}="{value}"\n')
    print('Created startup.cfg')
verify_kiosk()
verify_startup()
print(f'Kiosk identity verified: {name}; AdminContact and startup.cfg match saved configuration.')
KIOSK_PY
}

prepare(){
  configure_kiosk_password
  log 'Install general tools, R and development libraries'
  sudo apt-get update
  sudo apt-get install -y git curl wget build-essential pkg-config acl swaybg util-linux \
    r-base r-base-dev r-cran-shiny avahi-daemon desktop-file-utils \
    libxml2-dev libcurl4-openssl-dev libssl-dev libuv1-dev \
    libgdal-dev libgeos-dev libproj-dev libudunits2-dev \
    libfontconfig1-dev libharfbuzz-dev libfribidi-dev \
    libfreetype6-dev libpng-dev libtiff-dev libjpeg-dev
  log 'Install Firefox for independent local Shiny browser testing'
  local firefox_bin firefox_pkg account candidate
  candidate=$(apt-cache policy firefox | awk '/Candidate:/ {print $2; exit}')
  if [[ -n $candidate && $candidate != '(none)' ]]; then
    firefox_pkg=firefox
  else
    firefox_pkg=firefox-esr
  fi
  sudo apt-get install -y "$firefox_pkg"
  firefox_bin=$(command -v "$firefox_pkg") || die 'Firefox executable missing after installation.'
  "$firefox_bin" --version
  for account in "$ADMIN_NAME" "$USER_NAME"; do
    sudo -H -u "$account" python3 - "$firefox_bin" <<'PYFIREFOX'
from pathlib import Path
import sys, shutil, configparser
home=Path.home()
desktop=home/'Desktop'
desktop.mkdir(parents=True, exist_ok=True)
target=desktop/'Firefox.desktop'
backup=target.with_name(target.name+'.pre-motus.bak')
if target.exists() and not backup.exists():
    shutil.copy2(target, backup)
target.write_text('[Desktop Entry]\nVersion=1.0\nType=Application\nName=Firefox\nComment=Independent browser for kiosk testing\nExec='+sys.argv[1]+' %u\nIcon='+Path(sys.argv[1]).name+'\nTerminal=false\nCategories=Network;WebBrowser;\nStartupNotify=true\n')
target.chmod(0o755)
p=home/'.config/pcmanfm/default/pcmanfm.conf'
p.parent.mkdir(parents=True, exist_ok=True)
b=p.with_name(p.name+'.pre-motus.bak')
if p.exists() and not b.exists(): shutil.copy2(p,b)
c=configparser.ConfigParser(interpolation=None); c.optionxform=str
if p.exists(): c.read(p)
if not c.has_section('config'): c.add_section('config')
c.set('config','quick_exec','1')
with p.open('w') as f: c.write(f)
PYFIREFOX
    local account_home
    account_home=$(getent passwd "$account" | cut -d: -f6)
    sudo -H -u "$account" desktop-file-validate "$account_home/Desktop/Firefox.desktop"
    [[ $(sudo -H -u "$account" stat -c %U "$account_home/Desktop/Firefox.desktop") == "$account" ]] || die 'Firefox launcher ownership incorrect.'
  done
  configure_avahi

  log 'Grant admin full access across kiosk account home, including default ACL inheritance'
  grant_admin_access

  log 'Configure shared R package library and R environment'
  # Both maintenance accounts are trusted to modify shared R packages.
  # Never run R as root against this shared writable library.
  sudo groupadd -f motus-r
  sudo usermod -aG motus-r "$ADMIN_NAME"
  sudo usermod -aG motus-r "$USER_NAME"
  sudo test ! -L "$LIB_DIR" || die 'Shared R library must not be a symlink.'
  sudo install -d -m 2775 -o root -g motus-r "$LIB_DIR"
  sudo chgrp -R motus-r "$LIB_DIR"
  sudo chmod -R g+rwX "$LIB_DIR"
  sudo find "$LIB_DIR" -type d -exec chmod g+s {} +
  sudo find "$LIB_DIR" -type d -exec setfacl -m d:u::rwx,d:g::rwx,d:o::rx {} +
  sudo chown root:motus-r "$LIB_DIR"
  sudo chmod 2775 "$LIB_DIR"
  for account in "$ADMIN_NAME" "$USER_NAME"; do
    sudo -H -u "$account" id -nG | tr ' ' '\n' | grep -qx motus-r || die "Missing motus-r membership: $account"
    sudo -H -u "$account" test -w "$LIB_DIR" || die "Shared R library not writable: $account"
  done
  echo 'Both maintenance accounts can write the shared R library. Re-login or reboot to refresh existing graphical and SSH sessions.' 
  backup_once /etc/R/Renviron.site
  sudo python3 - <<'PY'
from pathlib import Path
import re
p=Path('/etc/R/Renviron.site')
s=p.read_text() if p.exists() else ''
lines=[x for x in s.splitlines() if not re.match(r'^\s*(R_LIBS_SITE|R_LIBS_USER)\s*=',x)]
lines += ['R_LIBS_SITE="/opt/motus/R-library:/usr/local/lib/R/site-library:/usr/lib/R/site-library:/usr/lib/R/library"', 'R_LIBS_USER=""']
p.write_text('\n'.join(lines).rstrip()+'\n')
PY

  log 'Install all 26 unique MOTUS_KIOSK R packages'
  sudo -H -u "$ADMIN_NAME" Rscript - <<'RSCRIPT'
packages <- c('shiny','shinymeta','shinyjs','shiny.i18n','shinyWidgets',
 'shinybusy','yaml','dplyr','rvest','tidyr','lubridate','sf',
 'tidyverse','DT','leaflet','leaflet.extras2','httr','glue',
 'data.table','anytime','stringr','xml2','rjson','fs','units','tictoc')
install.packages(packages, lib='/opt/motus/R-library', repos='https://cloud.r-project.org')
RSCRIPT
  for account in "$ADMIN_NAME" "$USER_NAME"; do
  sudo -H -u "$account" Rscript - <<'RSCRIPT'
stopifnot(.libPaths()[1] == "/opt/motus/R-library", file.access("/opt/motus/R-library", 2) == 0)
packages <- c('shiny','shinymeta','shinyjs','shiny.i18n','shinyWidgets',
 'shinybusy','yaml','dplyr','rvest','tidyr','lubridate','sf',
 'tidyverse','DT','leaflet','leaflet.extras2','httr','glue',
 'data.table','anytime','stringr','xml2','rjson','fs','units','tictoc')
missing <- packages[!vapply(packages, requireNamespace, logical(1), quietly=TRUE)]
if (length(missing)) stop('Missing R packages: ', paste(missing, collapse=', '))
cat('All 26 required R packages are available.\n')
RSCRIPT
  done

  log 'Install pinned RStudio Desktop ARM64 build'
  if ! dpkg-query -W -f='${Status}' rstudio 2>/dev/null | grep -q 'install ok installed'; then
    local tmp
    tmp=$(mktemp -d)
    TMP_RSTUDIO_DIR=$tmp
    chmod 755 "$tmp" # allow apt _apt sandbox user to inspect the downloaded .deb
    curl -fL --retry 3 -o "$tmp/$DEB_RSTUDIO" "$URL_RSTUDIO"
    # Refuse installations that remove other packages unexpectedly.
    local simulate
    simulate=$(sudo apt-get -s install "$tmp/$DEB_RSTUDIO") || die 'RStudio dependency simulation failed. Review the .deb manually.'
    if grep -qE '^Remv ' <<< "$simulate"; then
      printf '%s\n' "$simulate"
      die 'RStudio would remove packages; manual review required.'
    fi
    sudo apt-get install -y "$tmp/$DEB_RSTUDIO"
    rm -rf "$tmp"
    TMP_RSTUDIO_DIR=''
  fi

  log 'Create admin RStudio desktop launcher and PCManFM preference'
  mkdir -p "$HOME/Desktop" "$HOME/.config/pcmanfm/default"
  cat > "$HOME/Desktop/RStudio.desktop" <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=RStudio
Comment=RStudio Desktop IDE
Exec=env RSTUDIO_CHROMIUM_ARGUMENTS=--disable-gpu /usr/bin/rstudio
Icon=rstudio
Terminal=false
Categories=Development;IDE;
StartupNotify=true
EOF
  chmod +x "$HOME/Desktop/RStudio.desktop"
  python3 - <<'PY'
from pathlib import Path
import configparser
p=Path.home()/'.config/pcmanfm/default/pcmanfm.conf'
c=configparser.ConfigParser(interpolation=None)
c.optionxform=str
if p.exists(): c.read(p)
if not c.has_section('config'): c.add_section('config')
c.set('config','quick_exec','1')
with p.open('w') as f: c.write(f)
PY
  desktop-file-validate "$HOME/Desktop/RStudio.desktop"

  log "Initialize $KIOSK_NAME and startup.cfg without overwriting existing work"
  configure_named_kiosk prepare || die 'Named kiosk configuration failed; inspect the preceding error.'

  # The kiosk directory was just created; make sure its cache is writable.
  grant_admin_access
  sudo -H -u "$USER_NAME" test -r "$KIOSKS_DIR/$KIOSK_NAME/kiosk.cfg" \
    || die "kiosk account cannot read $KIOSK_NAME/kiosk.cfg"
  sudo -H -u "$USER_NAME" bash -c 'tmp=$(mktemp "$1/.motus-permissions.XXXXXX") && rm -f "$tmp"' _ \
    "$KIOSKS_DIR/$KIOSK_NAME/data/cache" \
    || die "kiosk account cannot write to $KIOSK_NAME/data/cache"

  cat <<EOF

PREPARE COMPLETED. MANUAL CHECKPOINT BEFORE ACTIVATE:
  1. Test RStudio Desktop/plots if desired.
  2. In terminal 1 (as admin):
     cd "$APP_DIR"
     sudo -H -u "$USER_NAME" /usr/bin/Rscript -e "shiny::runApp('.', host='127.0.0.1', port=8081, launch.browser=FALSE)"
  3. In terminal 2: source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
     motus_load_config && curl -fI http://127.0.0.1:8081
  4. On the Pi, open Firefox from the desktop to http://localhost:8081.
  5. IMPORTANT: Ctrl+C in terminal 1 to stop manual Shiny.
  6. Check: sudo ss -ltnp '( sport = :8081 )'  # no LISTEN rows
  7. Only then, return to the admin-owned Git installer directory:
     cd "${SCRIPT_DIR}"
     bash Rpi5-InstallSystem.sh activate

EOF
}

activate(){
  need setfacl
  log 'Confirm kiosk account can read the repository and write the named kiosk cache'
  configure_named_kiosk verify || die 'Named kiosk configuration differs from saved identity; inspect manually.'
  grant_admin_access
  sudo -H -u "$USER_NAME" test -r "$APP_DIR/startup.cfg" || die "kiosk account cannot read $APP_DIR/startup.cfg"
  sudo -H -u "$USER_NAME" test -r "$KIOSKS_DIR/$KIOSK_NAME/kiosk.cfg" \
    || die "kiosk account cannot read $KIOSK_NAME/kiosk.cfg"
  sudo -H -u "$USER_NAME" bash -c 'tmp=$(mktemp "$1/.motus-permissions.XXXXXX") && rm -f "$tmp"' _ \
    "$KIOSKS_DIR/$KIOSK_NAME/data/cache" \
    || die "kiosk account cannot write to $KIOSK_NAME/data/cache"

  log 'Check TCP port 8081 is free before enabling the service'
  local listeners
  listeners=$(sudo ss -H -ltnp '( sport = :8081 )') || die 'Port check failed.'
  [[ -z $listeners ]] || die "Port 8081 is occupied:\n$listeners\nStop the manual Shiny process with Ctrl+C."
  [[ -f "$APP_DIR/startup.cfg" ]] || die 'startup.cfg not created; run prepare first.'

  log 'Install OpenKiosk as admin BEFORE switching graphical autologin'
  if ! dpkg-query -W -f='${Status}' openkiosk 2>/dev/null | grep -q 'install ok installed'; then
    curl -fL --retry 3 -o "/tmp/$DEB_KIOSK" "$URL_KIOSK"
    sudo chmod 644 "/tmp/$DEB_KIOSK"
    sudo apt-get install -y "/tmp/$DEB_KIOSK"
  fi
  [[ $(dpkg-query -W -f='${Version}' openkiosk) == 115.20.0. ]] || die 'Unexpected OpenKiosk version; this installer is validated with 115.20.0.'
  log 'Normalize OpenKiosk application ownership'
  sudo find /usr/lib/OpenKiosk -xdev -exec chown -h root:root {} +
  sudo chown -h root:root /usr/bin/OpenKiosk
  sudo chown root:root /usr/share/applications/openkiosk.desktop
  sudo find /usr/share/icons/hicolor -type f -name openkiosk.png -exec chown root:root {} +
  [[ -z $(sudo find /usr/lib/OpenKiosk -xdev \( ! -user root -o ! -group root \) -print -quit) ]] || die 'OpenKiosk ownership correction failed.'
  [[ -z $(sudo find /usr/lib/OpenKiosk -xdev \( -type f -o -type d \) -perm /022 -print -quit) ]] || die 'Unexpected writable OpenKiosk installation entry.'
  log 'Disable system sleep and hibernation'
  sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
  for target in sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target; do
    [[ $(systemctl is-enabled "$target" || true) == masked ]] || die "Sleep target is not masked: $target"
  done

  log 'Install Shiny systemd service' 
  backup_once /etc/systemd/system/motus-shiny.service
  sudo tee /etc/systemd/system/motus-shiny.service >/dev/null <<EOF
[Unit]
Description=MOTUS_KIOSK R Shiny Application
Wants=network-online.target
After=network-online.target
[Service]
Type=simple
User=$USER_NAME
Group=$KIOSK_GROUP
WorkingDirectory=$APP_DIR
Environment=HOME=$KIOSK_HOME
ExecStart=/usr/bin/Rscript -e "shiny::runApp('.', host='127.0.0.1', port=8081, launch.browser=FALSE)"
Restart=always
RestartSec=10
[Install]
WantedBy=multi-user.target
EOF
  sudo systemd-analyze verify /etc/systemd/system/motus-shiny.service
  sudo systemctl daemon-reload
  sudo systemctl enable --now motus-shiny.service
  log 'Wait for Shiny HTTP readiness (retry while R and packages initialize)'
  local attempt ready=0
  for attempt in $(seq 1 45); do
    if curl -fsS --output /dev/null --max-time 3 http://127.0.0.1:8081/; then
      ready=1
      break
    fi
    sleep 2
  done
  if (( ready != 1 )); then
    sudo systemctl status motus-shiny.service --no-pager -l || true
    sudo journalctl -u motus-shiny.service -n 50 --no-pager || true
    die 'Shiny did not become HTTP-ready. Troubleshoot before reboot.'
  fi
  log "Shiny returned HTTP success on attempt $attempt"
  local main_pid
  main_pid=$(systemctl show motus-shiny.service -p MainPID --value)
  [[ $(ps -p "$main_pid" -o uid= | tr -d '[:space:]') == "$(id -u "$USER_NAME")" ]] \
    || die 'Shiny main process is not running as kiosk account.'
  systemctl show motus-shiny.service -p User -p Group -p Environment -p MainPID -p NRestarts

  log 'Configure persistent journald logging with rotation'
  sudo mkdir -p /etc/systemd/journald.conf.d
  backup_once /etc/systemd/journald.conf.d/90-motus-logging.conf
  sudo tee /etc/systemd/journald.conf.d/90-motus-logging.conf >/dev/null <<'EOF'
[Journal]
Storage=persistent
Compress=yes
SystemMaxUse=100M
SystemMaxFileSize=10M
MaxRetentionSec=30day
EOF
  sudo systemctl restart systemd-journald
  sudo journalctl --flush

  log 'Set LightDM autologin to kiosk account; preserve unrelated settings'
  [[ -f /usr/share/wayland-sessions/rpd-labwc.desktop ]] || die 'rpd-labwc session missing! Refusing LightDM changes.'
  backup_once /etc/lightdm/lightdm.conf
  sudo python3 - "$USER_NAME" <<'PY'
from pathlib import Path
import re, sys
p=Path('/etc/lightdm/lightdm.conf')
s=p.read_text() if p.exists() else ''
m=re.search(r'(?m)^\[Seat:\*\][ \t]*$',s)
if not m:
    s=s.rstrip('\n')+'\n\n[Seat:*]\n'
    m=re.search(r'(?m)^\[Seat:\*\][ \t]*$',s)
start=m.end()
nextsec=re.search(r'(?m)^\[[^\n]+\][ \t]*$',s[start:])
end=start+nextsec.start() if nextsec else len(s)
body=re.sub(r'(?m)^[ \t]*(?:autologin-user|autologin-user-timeout|autologin-session)[ \t]*=.*(?:\n|$)','',s[start:end])
settings=f'\nautologin-user={sys.argv[1]}\nautologin-user-timeout=0\nautologin-session=rpd-labwc\n'
p.write_text(s[:start]+settings+body+s[end:])
PY
  sudo systemctl set-default graphical.target
  motus_verify_lightdm "$USER_NAME" || die 'LightDM verification failed. Do not reboot.'
  log 'Activation complete. Reboot MANUALLY once verified.'
  echo 'NEXT: Without rebooting, run bash Rpi5-InstallDesktop.sh as admin from the trusted Git installer directory (code/scripts/rpi).'
  echo 'This programs OpenKiosk and Labwc autostart; reboot only after it completes.'
}

"$MODE"
