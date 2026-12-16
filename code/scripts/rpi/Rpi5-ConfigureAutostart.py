#!/usr/bin/env python3
"""System Labwc transformation; run only from the trusted admin checkout."""
import re, sys, shutil, os, tempfile, stat
from pathlib import Path
START = '# BEGIN MOTUS v020 desktop suppression'
END = '# END MOTUS v020 desktop suppression'
PC = '/usr/bin/lwrespawn /usr/bin/pcmanfm-pi &'
PANEL = '/usr/bin/lwrespawn /usr/bin/wf-panel-pi &'

def transform(text, user):
    if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_-]{0,31}', user) or user in ('root','admin'):
        raise ValueError('Invalid kiosk username')
    block = f'{START}\nif [ "$(id -un)" != "{user}" ]; then\n    {PC}\n    {PANEL}\nfi\n{END}\n'
    lines = text.splitlines(keepends=True)
    if START in text or END in text:
        if text.count(START)!=1 or text.count(END)!=1 or block not in text:
            raise ValueError('Existing managed block differs; inspect manually before continuing')
        if any(x.strip() in (PC,PANEL) for x in text.replace(block,'').splitlines()):
            raise ValueError('Duplicate desktop commands outside managed block')
        return text
    positions = [i for i,l in enumerate(lines) if l.strip() in (PC,PANEL)]
    if len(positions)!=2 or positions[1]!=positions[0]+1 or [lines[i].strip() for i in positions]!=[PC,PANEL] or any(lines[i].startswith((' ','\t')) for i in positions):
        raise ValueError('Unexpected system Labwc autostart; expected adjacent stock desktop commands. Inspect manually.')
    lines[positions[0]:positions[1]+1] = [block]
    return ''.join(lines)

def main():
    p=Path('/etc/xdg/labwc/autostart')
    if p.is_symlink() or not p.is_file(): raise ValueError('Missing or unsafe system Labwc autostart')
    before=p.read_text(); after=transform(before,sys.argv[1]); backup=p.with_name(p.name+'.pre-motus-v020')
    if backup.is_symlink(): raise ValueError('Unsafe backup symlink')
    if before==after: return
    if not backup.exists(): shutil.copy2(p,backup)
    st=p.stat(); fd,tmp=tempfile.mkstemp(dir=p.parent,prefix='.motus-autostart-')
    try:
        with os.fdopen(fd,'w') as f: f.write(after)
        os.chown(tmp,st.st_uid,st.st_gid); os.chmod(tmp,stat.S_IMODE(st.st_mode))
        import subprocess
        subprocess.run(['sh','-n',tmp],check=True)
        os.replace(tmp,p)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)
    print('System Labwc desktop suppression configured.')

if __name__=='__main__':
    try: main()
    except Exception as e: raise SystemExit(f'ERROR: {e}; do not reboot. Inspect /etc/xdg/labwc/autostart.')
