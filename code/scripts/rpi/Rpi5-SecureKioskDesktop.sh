#!/bin/bash
# MOTUS_KIOSK — Rpi5-SecureKioskDesktop.sh v003 (pre-release)
set -euo pipefail
umask 077
case "${1:---help}" in
  --help|-h) echo "Usage: sudo $0 --audit|--apply|--status"; exit 0;;
  --audit|--apply|--status) ;;
  *) echo "Usage: sudo $0 --audit|--apply|--status" >&2; exit 2;;
esac
[[ $# == 1 ]] || exit 2
[[ $EUID == 0 ]] || { echo 'Run as root using sudo.' >&2; exit 1; }
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config || exit 1
exec python3 - "$1" "$KIOSK_USER" "$KIOSK_HOME" <<'PY'
import os, sys, re, stat, subprocess, pwd, pathlib, xml.etree.ElementTree as ET, fcntl
from contextlib import ExitStack

VERSION = '003'
B = pathlib.Path('/var/backups/motus-kiosk-security/v001')  # reuse baseline, including upgrades
SYS = '/etc/xdg/labwc/rc.xml'
ENV = '/etc/xdg/labwc/environment'
AUTO = '/etc/systemd/system/getty@tty1.service.d/autologin.conf'
MASK = '/etc/systemd/system/ctrl-alt-del.target'
MGR = '/etc/systemd/system.conf.d/90-motus-kiosk-security.conf'
LOGIN = '/etc/systemd/logind.conf.d/90-motus-kiosk-security.conf'
SYSRQ = '/etc/sysctl.d/90-motus-kiosk-security.conf'
MANAGED = {MGR: '[Manager]\nCtrlAltDelBurstAction=none\n', LOGIN: '[Login]\n' + ''.join(f'Handle{k}Key{s}=ignore\n' for k in ('Power','Reboot','Suspend','Hibernate') for s in ('','LongPress')), SYSRQ: 'kernel.sysrq = 0\n'}
KEYS = ['C-A-Delete'] + [f'C-A-F{i}' for i in range(1,13)]
ASSIGN = re.compile(r'^\s*XKB_DEFAULT_OPTIONS\s*=\s*(.*?)\s*$')

def run(*args, check=True):
    return subprocess.run(args, check=check)

def discover():
    # Standard Raspberry Pi OS Labwc search paths; no kiosk username assumptions.
    dirs = {'/etc/xdg/labwc': 0, '/etc/skel/.config/labwc': 0}
    for account in pwd.getpwall():
        if account.pw_uid == 0 or 1000 <= account.pw_uid < 65534:
            home = account.pw_dir
            if home.startswith('/') and home != '/':
                dirs[os.path.join(home, '.config/labwc')] = account.pw_uid
    rc, env = {SYS: 0}, {ENV: 0}
    for directory, uid in sorted(dirs.items()):
        for name, result in [('rc.xml',rc),('environment',env)]:
            p = os.path.join(directory,name)
            if os.path.lexists(p): result[p] = uid
        d = pathlib.Path(directory)/'environment.d'
        if d.is_dir():
            for p in sorted(d.glob('*.env')): env[str(p)] = uid
    return rc, env

def keyboard(text, system=False):
    root = ET.fromstring(text)
    sections = root.findall('{*}keyboard')
    if len(sections)>1: raise ValueError('Multiple keyboard sections')
    if not sections and not system: return text
    # Retain other keyboard settings (repeat rate, numlock, etc.) and all other XML sections.
    # Reject nonstandard/prefixed keyboard syntax instead of guessing how to edit it.
    pattern = r'<keyboard(?:\s[^>]*)?\s*(?:/>|>.*?</keyboard\s*>)'
    bindings = '\n'.join(f'    <keybind key="{key}">\n      <action name="Execute" command="/usr/bin/true" />\n    </keybind>' for key in KEYS)
    if sections:
        match = re.search(pattern,text,re.S)
        if not match: raise ValueError('Unsupported keyboard XML formatting')
        raw = match.group()
        if raw.rstrip().endswith('/>') and not sections[0]:
            inner = ''
        else:
            inner = raw[raw.index('>')+1:raw.rfind('</keyboard')]
        # Strip default/keybind elements, including paired and self-closing variants.
        inner = re.sub(r'<(?:keybind|default)\b[^>]*?/>|<(keybind|default)\b[^>]*>.*?</\1\s*>','',inner,flags=re.S)
        inner = inner.strip()
        replacement = '<keyboard>\n' + ('    '+inner+'\n' if inner else '') + bindings + '\n  </keyboard>'
        updated = text[:match.start()]+replacement+text[match.end():]
    else:
        replacement = '<keyboard>\n    <numlock>off</numlock>\n'+bindings+'\n  </keyboard>'
        updated,n = re.subn(r'(</(?:openbox_config|labwc_config)\s*>)',lambda m: replacement+'\n'+m[0],text)
        if n!=1: raise ValueError('Unsupported XML root')
    k = ET.fromstring(updated).find('{*}keyboard')
    if k is None or k.findall('{*}default') or [e.get('key') for e in k.findall('{*}keybind')] != KEYS:
        raise ValueError('Keyboard validation failed')
    return updated

def environment(text, system=False):
    lines = text.splitlines(keepends=True)
    hits = [(i, ASSIGN.match(line.rstrip('\r\n'))) for i,line in enumerate(lines)]
    hits = [(i,m) for i,m in hits if m]
    if not hits and not system: return text
    value = hits[-1][1].group(1) if hits else '' # effective last assignment
    if value.startswith(('"',"'")):
        if len(value)<2 or value[-1]!=value[0]: raise ValueError('Unsupported quoted XKB options')
        value=value[1:-1]
    if not re.fullmatch(r'[A-Za-z0-9_:,+.\-\s]*',value):
        raise ValueError('Unsupported XKB options expression; inspect manually')
    opts = list(dict.fromkeys(x.strip() for x in value.split(',') if x.strip() and not x.strip().startswith('srvrkeys:')))
    opts.append('srvrkeys:none')
    setting = 'XKB_DEFAULT_OPTIONS='+','.join(opts)+'\n'
    if hits:
        last=hits[-1][0]; indices={i for i,m in hits}
        return ''.join(setting if i==last else line if i not in indices else '' for i,line in enumerate(lines))
    return text+('' if not text or text.endswith('\n') else '\n')+setting

def open_existing(path, uid, stack, writable=False):
    # Walk each directory without following symlinks, then retain the file descriptor.
    # Prevent privileged writes through a user-controlled symlink or hard link.
    flags = os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW
    d = os.open('/', flags)
    try:
        parts=path.split('/')[1:]
        for part in parts[:-1]:
            if part in ('','.','..'): raise ValueError('Unsafe path: '+path)
            nxt=os.open(part,flags,dir_fd=d); os.close(d); d=nxt
        fd=os.open(parts[-1], (os.O_RDWR if writable else os.O_RDONLY)|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=d)
    finally: os.close(d)
    st=os.fstat(fd)
    if not stat.S_ISREG(st.st_mode) or st.st_nlink!=1 or st.st_uid!=uid:
        os.close(fd); raise ValueError('Unexpected file type, owner or link count: '+path)
    return stack.enter_context(os.fdopen(fd,'r+b' if writable else 'rb'))

def read_text(f):
    return f.read().decode('utf-8')

def show(rc,env):
    with ExitStack() as stack:
        for p,uid in sorted(rc.items()):
            print('\n=== '+p+' ===',flush=True)
            if not os.path.exists(p): print('(absent)'); continue
            s=read_text(open_existing(p,uid,stack)); k=ET.fromstring(s).find('{*}keyboard')
            if k is None: print('(no keyboard section; inherits merged configuration)')
            else:
                print(ET.tostring(k,encoding='unicode'))
                print('Keyboard lockdown:', 'configured' if keyboard(s,p==SYS)==s else 'review / changes needed')
        for p,uid in sorted(env.items()):
            print('\n=== '+p+' ===')
            if not os.path.exists(p): print('(absent)'); continue
            s=read_text(open_existing(p,uid,stack))
            assignments=[line for line in s.splitlines() if ASSIGN.match(line)]
            print('\n'.join(assignments) or '(no XKB options assignment; inherits merged configuration)')
    print('\n=== Ctrl+Alt+Delete target ===',flush=True); run('systemctl','is-enabled','ctrl-alt-del.target',check=False)
    print('\n=== TTY1 service ===',flush=True); run('systemctl','cat','getty@tty1.service',check=False)
    for p in MANAGED:
        print('\n=== '+p+' ==='); print(pathlib.Path(p).read_text() if os.path.isfile(p) else '(absent)')
    print('\n=== Runtime SysRq and sessions ===',flush=True); run('sysctl','kernel.sysrq'); run('loginctl','list-sessions')
    print('\n=== Baseline backup manifest ==='); print((B/'manifest').read_text() if (B/'manifest').is_file() else '(none)')

def backup(p,data=None,source=None):
    manifest=B/'manifest'
    if p in (manifest.read_text().splitlines() if manifest.exists() else []): return
    dest=B/('original'+p)
    if source is not None or data is not None or os.path.lexists(p):
        dest.parent.mkdir(parents=True,exist_ok=True)
        if not os.path.lexists(dest):
            if source is not None: subprocess.run(['cp','-a','--',source,str(dest)],check=True)
            elif data is not None: dest.write_bytes(data) # troubleshooting copy, not an automated restore image
            else: subprocess.run(['cp','-a','--',p,str(dest)],check=True)
    with manifest.open('a') as f: f.write(p+'\n')

def apply(rc,env):
    if not os.path.isfile(SYS) or not os.path.isfile(ENV): raise ValueError('Expected Raspberry Pi OS Labwc configuration missing')
    if not os.path.isfile('/usr/bin/true'): raise ValueError('/usr/bin/true missing')
    if 'srvrkeys:none' not in pathlib.Path('/usr/share/X11/xkb/rules/evdev.lst').read_text(): raise ValueError('XKB option not supported')
    # Root-controlled files only; reject unexpected symlink paths before changing anything.
    for p in [AUTO,*MANAGED,str(B)]:
        if os.path.realpath(p)!=p: raise ValueError('Unexpected symlink: '+p)
    if os.path.lexists(MASK) and (not os.path.islink(MASK) or os.readlink(MASK)!='/dev/null'):
        raise ValueError('Unexpected existing Ctrl+Alt+Delete override: '+MASK)
    with ExitStack() as stack:
        staged=[]
        for group,transform,system in [(rc,keyboard,SYS),(env,environment,ENV)]:
            for p,uid in sorted(group.items()):
                f=open_existing(p,uid,stack,True); old=read_text(f)
                try: new=transform(old,p==system)
                except Exception as exc: raise ValueError(f'{p}: {exc}') from exc
                staged.append((p,f,old,new))
        B.mkdir(parents=True,exist_ok=True,mode=0o700)
        if B.stat().st_uid!=0 or B.stat().st_mode & 0o077: raise ValueError('Unsafe backup directory permissions')
        lock=stack.enter_context((B/'v002.lock').open('a')); fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        # v001 originals stay untouched. Adopt the pre-experiment system environment copy if available.
        for p,f,old,new in staged:
            pre=ENV+'.pre-motus-vt'
            if p==ENV and os.path.isfile(pre):
                original=read_text(open_existing(pre,0,stack)); backup(p,original.encode())
            else: backup(p,old.encode())
        for p in [AUTO,MASK,*MANAGED]: backup(p)
        for p,f,old,new in staged:
            if old==new: print('Unchanged: '+p); continue
            # Preserve existing ownership, permissions and ACLs; refuse concurrent edits.
            f.seek(0)
            if read_text(f)!=old: raise ValueError('Concurrent modification: '+p)
            f.seek(0); f.write(new.encode()); f.truncate(); f.flush(); os.fsync(f.fileno())
            print('Updated: '+p)
        pathlib.Path(AUTO).unlink(missing_ok=True)
        run('systemctl','mask','ctrl-alt-del.target')
        for p,value in MANAGED.items():
            path=pathlib.Path(p); path.parent.mkdir(parents=True,exist_ok=True)
            if path.exists():
                with open_existing(p,0,stack,True) as f:
                    f.seek(0); f.write(value.encode()); f.truncate(); f.flush(); os.fsync(f.fileno())
            else:
                fd=os.open(p,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o644)
                with os.fdopen(fd,'w') as f: f.write(value)
                os.chmod(p,0o644)
        run('systemctl','daemon-reload')
    print('\nConfiguration staged. No reboot or desktop restart performed.')
    print('Verify SSH access, then deliberately reboot with sudo reboot.')
    print('Baseline backups: '+str(B))
    print('Virtual terminal restriction: XKB srvrkeys:none + 12 Labwc no-op bindings.')
    print('Run --status and repeat physical keyboard acceptance tests after reboot.')


PANEL_DEFAULT = '/etc/xdg/wf-panel-pi/wf-panel-pi.ini'

def panel_transform(user_text, default_text):
    # Empty or missing user file inherits defaults. For a partial file, add only
    # missing widget lists from the system [panel] section.
    import configparser
    def parse(text):
        c=configparser.ConfigParser(interpolation=None, strict=True)
        c.read_string(text)
        return c
    default=parse(default_text)
    user=parse(user_text)
    if not default.has_section('panel'): raise ValueError('System panel section missing')
    text=user_text if user_text.strip() else default_text
    if not parse(text).has_section('panel'):
        text=text.rstrip()+'\n[panel]\n'
    for key in ('widgets_left','widgets_right'):
        c=parse(text)
        value=c.get('panel',key,fallback=default.get('panel',key))
        words=value.split()
        cleaned=[]
        for i,word in enumerate(words):
            if word=='netman': continue
            if word=='spacing2' and i and words[i-1]=='netman': continue
            cleaned.append(word)
        if c.has_option('panel',key) and words==cleaned: continue
        lines=text.splitlines(keepends=True)
        start=next(i for i,line in enumerate(lines) if line.strip()=='[panel]')
        end=next((i for i in range(start+1,len(lines)) if lines[i].lstrip().startswith('[')),len(lines))
        hits=[i for i in range(start+1,end) if re.match(r'^\s*'+key+r'\s*=',lines[i])]
        if len(hits)>1: raise ValueError('Duplicate widget list')
        new=key+'='+' '.join(cleaned)+'\n'
        if hits:
            i=hits[0]
            if i+1<end and lines[i+1].startswith((' ','\t')) and lines[i+1].strip(): raise ValueError('Unsupported multiline widget list')
            lines[i]=new
        else:
            if not lines[start].endswith('\n'): lines[start]+='\n'
            lines.insert(start+1,new)
        text=''.join(lines)
    for key in ('widgets_left','widgets_right'):
        if 'netman' in parse(text).get('panel',key).split(): raise ValueError('Panel validation failed')
    return text

def wifi_profiles():
    # UUID/type only: never query secret fields, never print passwords.
    rows=subprocess.check_output(['nmcli','-t','-f','UUID,TYPE','connection','show'],text=True).splitlines()
    for row in rows:
        uuid,typ=row.split(':',1)
        if typ not in ('wifi','802-11-wireless'): continue
        if not re.fullmatch(r'[0-9a-fA-F-]{36}',uuid): raise ValueError('Invalid profile UUID')
        data=subprocess.check_output(['nmcli','-g','connection.autoconnect,connection.autoconnect-retries','connection','show',uuid],text=True).splitlines()
        if len(data)!=2: raise ValueError('Unexpected nmcli profile output')
        yield uuid,data[0],data[1]

def network_security(applying):
    account=pwd.getpwnam(sys.argv[2]); home=sys.argv[3]
    if home!=account.pw_dir: raise ValueError('Kiosk account home mismatch')
    path=home+'/.config/wf-panel-pi/wf-panel-pi.ini'
    with ExitStack() as stack:
        default=read_text(open_existing(PANEL_DEFAULT,0,stack))
        exists=os.path.lexists(path)
        old=read_text(open_existing(path,account.pw_uid,stack)) if exists else ''
        new=panel_transform(old,default)
        profiles=list(wifi_profiles())
        print('\n=== Kiosk network panel: '+path+' ===')
        print('Netman:', 'disabled' if exists and old==new else 'changes needed')
        for uuid,auto,retries in profiles: print(f'Wi-Fi {uuid}: autoconnect={auto}, retries={retries}')
        if not applying: return
        # Use the same root-owned backup directory and baseline manifest as v002.
        if B.stat().st_uid!=0 or B.stat().st_mode & 0o077: raise ValueError('Unsafe backup directory')
        lock=stack.enter_context((B/'v002.lock').open('a')); fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        pre=path+'.pre-motus'
        if os.path.lexists(pre): backup(path,read_text(open_existing(pre,account.pw_uid,stack)).encode())
        else: backup(path,old.encode() if exists else None)
        if not exists or old!=new:
            # Create/replace as the kiosk account, never write privileged data through a user path.
            writer="""import os,sys,pathlib,tempfile,stat
p=pathlib.Path(sys.argv[1]); old=sys.argv[2]; existed=sys.argv[3]=='yes'
p.parent.mkdir(parents=True,exist_ok=True)
if p.is_symlink() or p.exists()!=existed or (existed and p.read_text()!=old): raise SystemExit('Panel changed during staging')
fd,tmp=tempfile.mkstemp(dir=p.parent,prefix='.motus-panel-')
try:
    with os.fdopen(fd,'w') as f: f.write(sys.stdin.read())
    os.chmod(tmp,stat.S_IMODE(p.stat().st_mode) if existed else 0o644)
    os.replace(tmp,p)
finally:
    if os.path.exists(tmp): os.unlink(tmp)
"""
            subprocess.run(['runuser','-u',account.pw_name,'--','python3','-c',writer,path,old,'yes' if exists else 'no'],input=new,text=True,check=True)
            print('Updated: '+path)
        else: print('Unchanged: '+path)
        # Keep prior retry values (no secrets) once per UUID, and respect disabled autoconnect.
        record=B/'wifi-retries-baseline.tsv'
        prior=record.read_text().splitlines() if record.exists() else []
        for uuid,auto,retries in profiles:
            if auto!='yes': print('Skipped disabled autoconnect: '+uuid); continue
            if not any(line.split('\t')[0]==uuid for line in prior):
                with record.open('a') as f: f.write(uuid+'\t'+retries+'\n')
            if retries.split()[0]=='0': print('Unchanged Wi-Fi retries: '+uuid); continue
            run('nmcli','connection','modify',uuid,'connection.autoconnect-retries','0')
            print('Updated Wi-Fi retries: '+uuid)
        print('NetworkManager remains running. No connection restarted.')

if __name__=='__main__':
    try:
        print('Rpi5-SecureKioskDesktop.sh v'+VERSION,flush=True)
        rc,env=discover()
        if sys.argv[1]=='--apply':
            apply(rc,env)
            network_security(True)
        else:
            show(rc,env)
            network_security(False)
    except (OSError,ValueError,KeyError,ET.ParseError,subprocess.CalledProcessError) as exc:
        print('ERROR: '+str(exc),file=sys.stderr); sys.exit(1)
PY
