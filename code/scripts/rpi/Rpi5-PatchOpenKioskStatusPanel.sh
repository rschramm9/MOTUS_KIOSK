#!/bin/bash
# MOTUS_KIOSK Linux status panel patch v1.03 (account-aware); run as the configured kiosk user after quitting OpenKiosk.
set -euo pipefail
[[ $(id -u) -ne 0 ]] || { echo 'Run as the configured kiosk user, not root.' >&2; exit 1; }
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config || exit 1
[[ $(id -un) == "$KIOSK_USER" ]] || { echo "Run as configured kiosk account: $KIOSK_USER" >&2; exit 1; }
echo "Patching OpenKiosk profiles for user: $(id -un)"
(( $# == 0 )) || { echo 'Usage: Rpi5-PatchOpenKioskStatusPanel.sh (no arguments)' >&2; exit 2; }
if pgrep -u "$(id -u)" -ix OpenKiosk >/dev/null; then
  echo 'Quit OpenKiosk before patching.' >&2; exit 1
fi
python3 - <<'PY'
from pathlib import Path
import configparser, re, shutil, os, tempfile, pwd
home=Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()
root=home/'.mdg'/'openkiosk'
ini=root/'profiles.ini'
if root.resolve()!=root or not ini.is_file() or ini.is_symlink():
    raise SystemExit(f'OpenKiosk profiles.ini not found or unsafe: {ini}. Launch and quit OpenKiosk first.')
config=configparser.ConfigParser(interpolation=None)
config.read(ini, encoding='utf-8')
profiles=[]
for section in config.sections():
    if not re.fullmatch(r'Profile\d+',section): continue
    entry=config[section]
    raw=entry.get('Path','')
    if not raw or entry.get('IsRelative') not in ('0','1'):
        raise SystemExit(f'Invalid profile entry: {section}')
    candidate=(root/raw) if entry['IsRelative']=='1' else Path(raw)
    if candidate.is_symlink() or not candidate.is_dir():
        raise SystemExit(f'Missing or unsafe profile directory: {candidate}')
    p=candidate.resolve(strict=True)
    if not p.is_relative_to(root) or p==root or not p.is_dir():
        raise SystemExit(f'Unverified profile, refusing to patch: {p}')
    if p not in profiles: profiles.append(p)
if not profiles: raise SystemExit('No registered OpenKiosk profiles found.')
cssblock='/* MOTUS status panel BEGIN */\n#statuspanel,\n#statuspanel-label {\n  display: none !important;\n}\n/* MOTUS status panel END */'
pref='user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);'
changes=[]
for p in profiles:
    chrome=p/'chrome'
    if chrome.is_symlink() or (chrome.exists() and not chrome.is_dir()): raise SystemExit(f'Unsafe chrome directory: {chrome}')
    for f in (chrome/'userChrome.css',p/'user.js'):
        backup=f.with_name(f.name+'.pre-motus.bak')
        if f.is_symlink() or backup.is_symlink() or (f.exists() and not f.is_file()) or (backup.exists() and not backup.is_file()):
            raise SystemExit(f'Unsafe file: {f}')
        old=f.read_text(encoding='utf-8') if f.exists() else ''
        if f.name=='userChrome.css':
            clean=re.sub(r'/\* MOTUS status panel BEGIN \*/.*?/\* MOTUS status panel END \*/','',old,flags=re.S).rstrip()
            new=(clean+'\n\n' if clean else '')+cssblock+'\n'
        else:
            clean=re.sub(r'(?m)^[ \t]*user_pref\([ \t]*"toolkit\.legacyUserProfileCustomizations\.stylesheets"[ \t]*,[^\n]*\);[ \t]*$','',old).rstrip()
            new=(clean+'\n' if clean else '')+pref+'\n'
        changes.append((f,backup,old,new))
for f,backup,old,new in changes:
    if f.exists() and old==new: continue
    f.parent.mkdir(exist_ok=True)
    if f.exists() and not backup.exists(): shutil.copy2(f,backup)
    fd,tmp=tempfile.mkstemp(prefix='.motus-',dir=f.parent)
    try:
        with os.fdopen(fd,'w',encoding='utf-8') as out: out.write(new)
        if f.exists(): os.chmod(tmp,f.stat().st_mode & 0o777)
        os.replace(tmp,f)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)
for f,_,_,new in changes:
    if f.read_text(encoding='utf-8')!=new: raise SystemExit(f'Verification failed: {f}')
for p in profiles: print(f'Patched and verified: {p}')
print(f'SUCCESS: {len(profiles)} OpenKiosk profile(s). Restart OpenKiosk to activate.')
PY
