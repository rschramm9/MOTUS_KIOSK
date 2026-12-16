#!/usr/bin/env bash
# MOTUS_KIOSK desktop configuration — Raspberry Pi 5 / Debian 13
# v022: run as admin from the trusted Git checkout; Rpi5-OpenKiosk.cfg is tracked alongside.
set -Eeuo pipefail
trap 'echo "ERROR: Desktop configuration did not complete. No reboot has been initiated. Correct the error and rerun: bash Rpi5-InstallDesktop.sh" >&2' ERR
fail() { echo "ERROR: $*" >&2; exit 1; }

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$SCRIPT_DIR/Rpi5-InstallCommon.sh"
motus_load_config || exit 1
motus_require_kiosk_identity || exit 1
CFG="$SCRIPT_DIR/Rpi5-OpenKiosk.cfg"
DEST=/usr/lib/OpenKiosk/openkiosk.cfg
LIGHTDM=/etc/lightdm/lightdm.conf

printf '\nMOTUS_KIOSK — automated desktop and OpenKiosk configuration\n'
printf 'Run after system installation, Shiny service setup and OpenKiosk 115 installation.\n'
printf 'No manual OpenKiosk configuration is required.\n\n'
[[ $(id -un) == admin ]] || fail 'Run this script as admin (without sudo).'
id "$KIOSK_USER" >/dev/null || fail 'Create kiosk account first.'
[[ $(getent passwd "$KIOSK_USER" | cut -d: -f6) == "$KIOSK_HOME" ]] || fail 'Unexpected kiosk account home directory.'
sudo -H -u "$KIOSK_USER" test -d "$KIOSK_HOME" || fail 'kiosk account home directory not found.'
[[ -x /bin/OpenKiosk && -f "$DEST" ]] || fail 'Install OpenKiosk 115 first.'
[[ -f "$CFG" ]] || fail 'Rpi5-OpenKiosk.cfg missing from the Git installer directory.'
[[ -f "$LIGHTDM" ]] || fail 'LightDM configuration not found.'
[[ -f /usr/share/wayland-sessions/rpd-labwc.desktop ]] || fail 'rpd-labwc session not found.'
command -v python3 >/dev/null || fail 'Python 3 is required.'
[[ $(head -n 1 "$CFG") == '// *IMPORTANT* DO NOT REMOVE THIS LINE' ]] || fail 'Invalid OpenKiosk configuration header.'
sudo -v
motus_check_install_revision "$SCRIPT_DIR" || exit 1
systemctl is-active --quiet motus-shiny.service || fail 'Start motus-shiny.service first.'
curl -fsS --max-time 15 http://127.0.0.1:8081/ -o /dev/null || fail 'Shiny is not responding on port 8081.'

# Preserve the original global configuration once; do not alter user profiles.
echo 'Installing global OpenKiosk preferences...'
if ! sudo test -e "$DEST.original"; then
    sudo cp -a -- "$DEST" "$DEST.original"
fi
sudo install -o root -g root -m 644 -- "$CFG" "$DEST"
sudo cmp -- "$CFG" "$DEST"

# Set only the three active autologin options within [Seat:*].
echo 'Configuring LightDM automatic login...'
sudo python3 - "$KIOSK_USER" <<'PY'
from pathlib import Path
import re, sys
import shutil
p = Path('/etc/lightdm/lightdm.conf')
b = p.with_name(p.name + '.backup')
if not b.exists():
    shutil.copy2(p, b)
text = p.read_text()
section = re.search(r'(?m)^\[Seat:\*\][ \t]*$', text)
if not section:
    text = text.rstrip('\n') + '\n\n[Seat:*]\n'
    section = re.search(r'(?m)^\[Seat:\*\][ \t]*$', text)
start = section.end()
following = re.search(r'(?m)^\[[^\n]+\][ \t]*$', text[start:])
end = start + following.start() if following else len(text)
body = re.sub(r'(?m)^[ \t]*(?:autologin-user|autologin-user-timeout|autologin-session)[ \t]*=.*(?:\n|$)', '', text[start:end])
settings = f'\nautologin-user={sys.argv[1]}\nautologin-user-timeout=0\nautologin-session=rpd-labwc\n'
p.write_text(text[:start] + settings + body.lstrip('\n') + text[end:])
PY

# Ensure US keyboard layout for the Labwc Wayland session. Preserve all other settings.
# This fixes the Raspberry Pi OS default "gb" layout even if /etc/default/keyboard is "us".
echo 'Configuring Labwc US keyboard layout...'
sudo python3 - <<'PYKEYBOARD'
from pathlib import Path
import shutil
p = Path('/etc/xdg/labwc/environment')
if not p.is_file():
    raise SystemExit('ERROR: /etc/xdg/labwc/environment is missing; refusing to create a replacement')
b = p.with_name(p.name + '.pre-motus.bak')
if not b.exists():
    shutil.copy2(p, b)
lines = p.read_text().splitlines(keepends=True)
out = []
found = False
for line in lines:
    if line.lstrip().startswith('XKB_DEFAULT_LAYOUT=') and not line.lstrip().startswith('#'):
        if not found:
            out.append('XKB_DEFAULT_LAYOUT=us\n')
            found = True
        # Suppress duplicate active layout settings.
    else:
        out.append(line)
if not found:
    if out and not out[-1].endswith('\n'):
        out.append('\n')
    out.append('XKB_DEFAULT_LAYOUT=us\n')
p.write_text(''.join(out))
PYKEYBOARD
sudo grep -n '^XKB_DEFAULT_LAYOUT=us$' /etc/xdg/labwc/environment

# Install the validated root-owned runtime and short Labwc wrapper.
echo 'Configuring Labwc desktop suppression and OpenKiosk recovery...'
RUNTIME=/usr/local/lib/motus-kiosk
WRAPPER="$SCRIPT_DIR/Rpi5-LabwcAutostart.sh"
for asset in Rpi5-KioskAutostart.sh Rpi5-LabwcAutostart.sh Rpi5-ConfigureAutostart.py MotusKioskLoading.png MotusKioskConnecting.png MotusKioskUnavailable.png Rpi5-Startup.conf; do
    [[ -f "$SCRIPT_DIR/$asset" && ! -L "$SCRIPT_DIR/$asset" ]] || fail "Missing or unsafe installer resource: $asset"
done
for cmd in bash flock curl logger systemctl; do
    command -v "$cmd" >/dev/null || fail "Missing runtime utility: $cmd"
done
[[ -x /usr/bin/swaybg ]] || fail 'swaybg is missing.'
bash -n "$SCRIPT_DIR/Rpi5-KioskAutostart.sh"
sh -n "$WRAPPER"
sudo test ! -L "$RUNTIME" || fail 'Unsafe runtime directory symlink.'
sudo test ! -L "$RUNTIME/splash" || fail 'Unsafe splash directory symlink.'
sudo install -d -o root -g root -m 755 "$RUNTIME" "$RUNTIME/splash" /etc/motus-kiosk
if ! sudo test -e /etc/motus-kiosk/startup.conf; then
    sudo install -o root -g root -m 644 "$SCRIPT_DIR/Rpi5-Startup.conf" /etc/motus-kiosk/startup.conf
fi
sudo test ! -L /etc/motus-kiosk/startup.conf || fail 'Unsafe startup configuration symlink.'
sudo -H -u "$KIOSK_USER" test -r /etc/motus-kiosk/startup.conf || fail 'Startup configuration unreadable.'
sudo test ! -L "$RUNTIME/Rpi5-KioskAutostart.sh" || fail 'Unsafe supervisor symlink.'
sudo install -o root -g root -m 755 "$SCRIPT_DIR/Rpi5-KioskAutostart.sh" "$RUNTIME/Rpi5-KioskAutostart.sh"
sudo cmp "$SCRIPT_DIR/Rpi5-KioskAutostart.sh" "$RUNTIME/Rpi5-KioskAutostart.sh"
for image in MotusKioskLoading.png MotusKioskConnecting.png MotusKioskUnavailable.png; do
    sudo test ! -L "$RUNTIME/splash/$image" || fail "Unsafe splash symlink: $image"
    sudo install -o root -g root -m 644 "$SCRIPT_DIR/$image" "$RUNTIME/splash/$image"
    sudo cmp "$SCRIPT_DIR/$image" "$RUNTIME/splash/$image"
    sudo -H -u "$KIOSK_USER" test -r "$RUNTIME/splash/$image"
done
sudo -H -u "$KIOSK_USER" test -x "$RUNTIME/Rpi5-KioskAutostart.sh"
sudo -H -u "$KIOSK_USER" python3 -c '
from pathlib import Path
import sys, shutil, os, tempfile, subprocess
p=Path.home()/".config/labwc/autostart"
p.parent.mkdir(parents=True, exist_ok=True)
if p.is_symlink(): raise SystemExit("ERROR: unsafe kiosk autostart symlink")
data=sys.stdin.read()
old=p.read_text() if p.exists() else ""
if old!=data:
    if any(line.strip() and not line.lstrip().startswith("#") and line.strip()!="/bin/OpenKiosk &" for line in old.splitlines()):
        raise SystemExit("ERROR: custom kiosk autostart detected; inspect manually. No automatic replacement.")
    backup=p.with_name(p.name+".pre-motus-v020")
    if backup.is_symlink(): raise SystemExit("ERROR: unsafe autostart backup symlink")
    if p.exists() and not backup.exists(): shutil.copy2(p,backup)
    fd,tmp=tempfile.mkstemp(dir=p.parent,prefix=".motus-autostart-")
    try:
        with os.fdopen(fd,"w") as f: f.write(data)
        subprocess.run(["sh","-n",tmp],check=True)
        os.chmod(tmp,0o755); os.replace(tmp,p)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)
' < "$WRAPPER"
sudo python3 "$SCRIPT_DIR/Rpi5-ConfigureAutostart.py" "$KIOSK_USER"
sudo sh -n /etc/xdg/labwc/autostart
sudo -H -u "$KIOSK_USER" sh -n "$KIOSK_HOME/.config/labwc/autostart"
sudo -H -u "$KIOSK_USER" cat "$KIOSK_HOME/.config/labwc/autostart" | cmp - "$WRAPPER"
# Preserve the previous desktop installer's PCManFM quick-launch preference.
# Changes are performed as kiosk account; other keys/settings remain untouched.
echo 'Configuring PCManFM executable desktop shortcuts...'
sudo -u "$KIOSK_USER" -H python3 - <<'PYPC'
from pathlib import Path
import configparser
import shutil
p = Path.home() / '.config/pcmanfm/default/pcmanfm.conf'
p.parent.mkdir(parents=True, exist_ok=True)
if p.exists():
    b = p.with_name(p.name + '.pre-motus.bak')
    if not b.exists(): shutil.copy2(p, b)
c = configparser.ConfigParser(interpolation=None, strict=False)
c.optionxform = str
if p.exists(): c.read(p)
if not c.has_section('config'): c.add_section('config')
c.set('config', 'quick_exec', '1')
with p.open('w') as f: c.write(f)
PYPC
sudo -u "$KIOSK_USER" grep -n '^quick_exec *= *1' "$KIOSK_HOME/.config/pcmanfm/default/pcmanfm.conf"

# Create the RStudio launcher owned by kiosk account, independent of the admin launcher.
# The same GPU workaround is used for both accounts.
echo 'Creating RStudio desktop launcher for kiosk account...'
[[ -x /usr/bin/rstudio ]] || fail 'RStudio executable missing; complete the prepare phase first.'
sudo -u "$KIOSK_USER" -H python3 - <<'PYRSTUDIO'
from pathlib import Path
import shutil
p = Path.home() / 'Desktop/RStudio.desktop'
p.parent.mkdir(parents=True, exist_ok=True)
if p.exists():
    b = p.with_name(p.name + '.pre-motus.bak')
    if not b.exists():
        shutil.copy2(p, b)
p.write_text("""[Desktop Entry]
Version=1.0
Type=Application
Name=RStudio
Comment=RStudio Desktop IDE
Exec=env RSTUDIO_CHROMIUM_ARGUMENTS=--disable-gpu /usr/bin/rstudio
Icon=rstudio
Terminal=false
Categories=Development;IDE;
StartupNotify=true
""")
p.chmod(0o755)
PYRSTUDIO
sudo -u "$KIOSK_USER" desktop-file-validate "$KIOSK_HOME/Desktop/RStudio.desktop"
[[ $(sudo -H -u "$KIOSK_USER" stat -c '%U' "$KIOSK_HOME/Desktop/RStudio.desktop") == "$KIOSK_USER" ]] || fail 'RStudio launcher owner is incorrect.'

# Provide password-protected Shiny launchers for both admin and kiosk account.
# Terminal=true allows each account to enter its own sudo password; no NOPASSWD rule.
echo 'Creating MOTUS_KIOSK Shiny Stop and Restart launchers for admin and kiosk account...'
for account in "$KIOSK_USER" admin; do
    sudo -u "$account" -H mkdir -p "$(getent passwd "$account" | cut -d: -f6)/.local/bin" "$(getent passwd "$account" | cut -d: -f6)/Desktop"
done
for account in "$KIOSK_USER" admin; do
  sudo -H -u "$account" python3 - <<'PYSHINY'
from pathlib import Path
import shutil, pwd, os
helper_text = '''#!/usr/bin/env bash
# Manage the Shiny service; invoked from a terminal desktop launcher.
set -u
SERVICE=motus-shiny.service
ACTION=${1:-}
case "$ACTION" in
  stop|restart) ;;
  *) echo "Usage: $0 stop|restart"; exit 2 ;;
esac
printf '\\nMOTUS_KIOSK Shiny server — %s\\n\\n' "$ACTION"
printf 'Administrative authorization is required; you may be prompted for your sudo password.\\n'
result=0
if ! sudo -v; then
  echo 'ERROR: sudo authentication failed.'
  result=1
elif ! sudo systemctl "$ACTION" "$SERVICE"; then
  echo "ERROR: systemctl $ACTION failed."
  result=1
elif [[ "$ACTION" == stop ]]; then
  if systemctl is-active --quiet "$SERVICE"; then
    echo 'WARNING: service is still active; inspect systemctl status.'
    result=1
  else
    echo 'SUCCESS: Shiny service is stopped. OpenKiosk will not have its server until restarted.'
  fi
else
  if systemctl is-active --quiet "$SERVICE"; then
    echo 'The service has restarted. You may need to refresh your browser.'
    echo 'Waiting for Shiny to respond on http://127.0.0.1:8081 ...'
    ready=0
    for ((attempt=1; attempt<=30; attempt++)); do
      if curl --silent --fail --max-time 3 --output /dev/null http://127.0.0.1:8081/; then
        ready=1
        break
      fi
      sleep 2
    done
    if [[ "$ready" -eq 1 ]]; then
      echo 'SUCCESS: Shiny HTTP endpoint is responding.'
    else
      echo 'WARNING: service is active but Shiny is not yet responding on HTTP port 8081.'
      echo 'Inspect: journalctl -u motus-shiny.service -n 50 --no-pager'
      result=1
    fi
  else
    echo 'ERROR: service is not active after restart; inspect systemctl status and journalctl.'
    result=1
  fi
fi
printf '\\nService status: '
systemctl is-active "$SERVICE" || true
printf '\\nPress Enter to close this window...'
read -r _ || true
exit "$result"
'''
entries = {
    'MOTUS_KIOSK Stop Server.desktop': (
        'MOTUS_KIOSK Stop Server', 'Stop the Shiny web server', 'stop', 'process-stop'
    ),
    'MOTUS_KIOSK Restart Server.desktop': (
        'MOTUS_KIOSK Restart Server', 'Restart Shiny and verify HTTP readiness', 'restart', 'view-refresh'
    ),
}
for username, home in [(pwd.getpwuid(os.getuid()).pw_name, Path(pwd.getpwuid(os.getuid()).pw_dir))]:
    bin_dir = home / '.local/bin'
    desktop = home / 'Desktop'
    bin_dir.mkdir(parents=True, exist_ok=True)
    desktop.mkdir(parents=True, exist_ok=True)
    script = bin_dir / 'Rpi5-ShinyControl.sh'
    backup = script.with_name(script.name + '.pre-motus.bak')
    if script.exists() and not backup.exists():
        shutil.copy2(script, backup)
    script.write_text(helper_text)
    script.chmod(0o755)
    for filename, (name, description, action, icon) in entries.items():
        target = desktop / filename
        backup = target.with_name(target.name + '.pre-motus.bak')
        if target.exists() and not backup.exists():
            shutil.copy2(target, backup)
        target.write_text(f'''[Desktop Entry]
Version=1.0
Type=Application
Name={name}
Comment={description}
Exec={script} {action}
Icon={icon}
Terminal=true
Categories=System;
StartupNotify=false
''')
        target.chmod(0o755)
    print(f'Installed service-control helper and launchers for {username}: {desktop}')
PYSHINY
done
for account in "$KIOSK_USER" admin; do
    account_home=$(getent passwd "$account" | cut -d: -f6)
    [[ -n "$account_home" ]] || fail "Missing home directory for $account"
    sudo -u "$account" bash -n "$account_home/.local/bin/Rpi5-ShinyControl.sh"
    for launcher in "$account_home/Desktop/MOTUS_KIOSK Stop Server.desktop" "$account_home/Desktop/MOTUS_KIOSK Restart Server.desktop"; do
        sudo -u "$account" desktop-file-validate "$launcher"
        [[ $(sudo -H -u "$account" stat -c '%U' "$launcher") == "$account" ]] || fail "Desktop launcher owner incorrect: $launcher"
    done
done

# Apply the validated system-wide keyboard lockdown only after desktop configuration.
[[ -f "$SCRIPT_DIR/Rpi5-SecureKioskDesktop.sh" ]] || fail 'Desktop security script missing.'
sudo bash "$SCRIPT_DIR/Rpi5-SecureKioskDesktop.sh" --apply
sudo systemctl set-default graphical.target
motus_verify_lightdm "$KIOSK_USER" || fail 'Unexpected effective LightDM configuration; do not reboot.'
sudo grep -F "BEGIN MOTUS v020 desktop suppression" /etc/xdg/labwc/autostart
printf '\nSUCCESS: Desktop setup is complete, including kiosk account RStudio and both accounts Shiny management launchers.\n'
printf 'Reboot the Raspberry Pi and test that MOTUS_KIOSK automatically starts.\n'
printf 'Verify that OpenKiosk displays the %s application on port 8081.\n' "$KIOSK_NAME"
printf 'If you cannot reboot locally, use an admin SSH session.\n'
printf '  sudo reboot\n'
printf 'After the first successful OpenKiosk startup, use its authenticated exit and run bash code/scripts/rpi/Rpi5-PatchOpenKioskStatusPanel.sh from the project root as %s (not root).\n' "$KIOSK_USER"
