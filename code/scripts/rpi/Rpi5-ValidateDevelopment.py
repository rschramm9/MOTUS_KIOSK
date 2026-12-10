import pathlib, re, subprocess, tempfile, os, hashlib
root=pathlib.Path(__file__).resolve().parent
files=[*root.glob('*.sh'),*root.glob('soaktest/*.sh'),root/'soaktest/Rpi5-SoakDiagnostics']
for f in files: subprocess.run(['bash','-n',str(f)],check=True)
print(f'PASS: bash syntax ({len(files)} scripts)')
blocks=[]
for f in files:
 s=f.read_text()
 lines=s.splitlines()
 for i,l in enumerate(lines):
  m=re.search(r"python3\s+.*<<'([A-Z_]+)'",l)
  if not m: continue
  end=lines.index(m.group(1),i+1)
  body='\n'.join(lines[i+1:end])+'\n'
  compile(body,str(f)+':'+str(i+1),'exec'); blocks.append((f.name,body))
print(f'PASS: embedded Python syntax ({len(blocks)} blocks)')
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); cfg=t/'motus-kiosk'; cfg.mkdir(); conf=cfg/'install.conf'; conf.write_text('KIOSK_USER=FIELD_KIOSK\n'); conf.chmod(0o644)
 helper=t/'helper.sh'; helper.write_text((root/'Rpi5-InstallCommon.sh').read_text().replace('/etc/motus-kiosk',str(cfg)).replace('[[ $owner == 0',f'[[ $owner == {os.getuid()}'))
 mock='''getent(){ case "$2" in FIELD_KIOSK) echo 'FIELD_KIOSK:x:1200:1234::/srv/kiosks/field:/bin/bash';; MOTUS_USER) echo 'MOTUS_USER:x:1001:1001::/home/MOTUS_USER:/bin/bash';; admin) echo 'admin:x:1000:1000::/home/admin:/bin/bash';; *) return 2;; esac; }; id(){ [[ $1 == -gn ]] && { [[ $2 == FIELD_KIOSK ]] && echo fieldgroup || echo MOTUS_USER; }; };'''
 cmd=f'source "{helper}"; {mock} motus_load_config && printf "%s|%s|%s|%s\\n" "$KIOSK_USER" "$KIOSK_HOME" "$KIOSK_GROUP" "$APP_DIR"'
 def check(value,expected=None):
  conf.write_text(value); p=subprocess.run(['bash','-c',cmd],capture_output=True,text=True)
  if expected is None: assert p.returncode!=0,(value,p.stdout,p.stderr)
  else: assert p.returncode==0 and p.stdout.strip()==expected,(value,p.stdout,p.stderr)
 check('KIOSK_USER=FIELD_KIOSK\n','FIELD_KIOSK|/srv/kiosks/field|fieldgroup|/srv/kiosks/field/Projects/MOTUS_KIOSK')
 check('KIOSK_USER=MOTUS_USER\n','MOTUS_USER|/home/MOTUS_USER|MOTUS_USER|/home/MOTUS_USER/Projects/MOTUS_KIOSK')
 for v in ['KIOSK_USER=root\n','KIOSK_USER=admin\n','KIOSK_USER=missing\n','KIOSK_USER=$(touch /tmp/motus_bad)\n','KIOSK_USER=FIELD_KIOSK\nKIOSK_USER=MOTUS_USER\n']: check(v)
 conf.write_text('KIOSK_USER=FIELD_KIOSK\n'); conf.chmod(0o666); p=subprocess.run(['bash','-c',cmd],capture_output=True); assert p.returncode!=0
 print('PASS: default and alternative identity, distinct home/group, invalid input, unsafe permissions')
 for name,body in blocks:
  if "Path('/etc/lightdm/lightdm.conf')" in body:
   dest=t/(name+'.lightdm.conf'); dest.write_text('[Seat:*]\nautologin-user=OLD\nuser-session=rpd-labwc\n[Other]\nfoo=bar\n')
   code=body.replace('/etc/lightdm/lightdm.conf',str(dest)); subprocess.run(['python','-c',code,'FIELD_KIOSK'],check=True)
   output=dest.read_text(); assert output.count('autologin-user=FIELD_KIOSK')==1 and 'foo=bar' in output and 'autologin-user=OLD' not in output
   subprocess.run(['python','-c',code,'FIELD_KIOSK'],check=True); assert dest.read_text().count('autologin-user=FIELD_KIOSK')==1
 print('PASS: both LightDM transformations with alternate account and repeated application')
security=next(body for name,body in blocks if name=='Rpi5-SecureKioskDesktop.sh')
ns={'__name__':'test'}; exec(compile(security,'security','exec'),ns)
base='[panel]\nwidgets_left=smenu launchers\nwidgets_right=tray spacing2 netman spacing2 clock\nlaunchers=pcmanfm\n'
transform=ns['panel_transform']
for original in ('',base,'[panel]\nwidgets_right=clock netman spacing2 updater\ncustom=yes\n','[other]\nfoo=bar\n'):
 result=transform(original,base)
 assert ' netman ' not in result and transform(result,base)==result
 if 'custom=yes' in original: assert 'custom=yes' in result
 if '[other]' in original: assert 'foo=bar' in result
print('PASS: panel transformation, empty/partial/custom configuration and idempotence')
original_check_output=subprocess.check_output
ns['subprocess'].check_output=lambda args,**kw: ('11111111-1111-1111-1111-111111111111:802-11-wireless\n22222222-2222-2222-2222-222222222222:802-3-ethernet\n' if args[1]=='-t' else 'yes\n-1\n')
assert list(ns['wifi_profiles']())==[('11111111-1111-1111-1111-111111111111','yes','-1')]
subprocess.check_output=original_check_output
print('PASS: mocked Wi-Fi profile enumeration excludes Ethernet')
wrapper=(root/'Rpi5-BuildCache.sh').read_text()
assert '"$SCRIPT_DIR/../../.."' in wrapper and '*/code/scripts/rpi' in wrapper
assert (root/'../../..').resolve().name=='MOTUS_KIOSK'
print('PASS: new BuildCache relative project path')

# Exercise Git-only bootstrap guards with real commits; no real account or sudo changes.
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); admin=t/'admin'; kiosk=t/'kiosk'; seed=t/'seed'; remote=t/'remote.git'; seed.mkdir()
 def git(path,*args):
  return subprocess.run(['git','-C',str(path),*args],check=True,capture_output=True,text=True).stdout.strip()
 git(seed,'init','-q','-b','main'); git(seed,'config','user.name','MOTUS validation'); git(seed,'config','user.email','validation@example.invalid')
 scripts=seed/'code/scripts/rpi'; scripts.mkdir(parents=True)
 (scripts/'Rpi5-Test.sh').write_text('#!/bin/bash\ntrue\n')
 app=seed/'kiosks/DEFAULT'; app.mkdir(parents=True); (app/'kiosk.cfg').write_text('example\n')
 git(seed,'add','.'); git(seed,'commit','-qm','baseline')
 subprocess.run(['git','clone','-q','--bare',str(seed),str(remote)],check=True)
 git(remote,'config','uploadpack.allowFilter','true')
 subprocess.run(['git','clone','-q','--branch','main','--filter=blob:none','--sparse',remote.as_uri(),str(admin)],check=True)
 admin.chmod(0o700); git(admin,'sparse-checkout','set','code/scripts/rpi'); scripts=admin/'code/scripts/rpi'
 git(admin,'config','user.name','MOTUS validation'); git(admin,'config','user.email','validation@example.invalid')
 subprocess.run(['git','clone','-q','--branch','main',remote.as_uri(),str(kiosk)],check=True)
 assert (scripts/'Rpi5-Test.sh').is_file() and not (admin/'kiosks').exists() and (kiosk/'kiosks/DEFAULT/kiosk.cfg').is_file()
 print('PASS: actual sparse admin and full kiosk Git clones from a local bare remote')
 def check_git(expected=True,revision_only=False):
  function='motus_admin_checkout_revision' if revision_only else 'motus_check_install_revision'
  command=f'''source "$1"; KIOSK_USER=FIELD_KIOSK; APP_DIR="$2"; sudo() {{ shift 3; "$@"; }}; {function} "$3"'''
  result=subprocess.run(['bash','-c',command,'_',str(root/'Rpi5-InstallCommon.sh'),str(kiosk),str(scripts)],capture_output=True,text=True)
  assert (result.returncode==0)==expected,(result.stdout,result.stderr)
 check_git(); check_git(revision_only=True)
 admin.chmod(0o755); check_git(False,True); admin.chmod(0o700)
 (scripts/'Rpi5-Test.sh').write_text('modified\n'); check_git(False); git(admin,'restore','code/scripts/rpi/Rpi5-Test.sh')
 (kiosk/'code/scripts/rpi/Rpi5-Test.sh').write_text('modified\n'); check_git(False); git(kiosk,'restore','code/scripts/rpi/Rpi5-Test.sh')
 (kiosk/'startup.cfg').write_text('local data\n'); check_git()
 (admin/'revision.txt').write_text('new revision\n'); git(admin,'add','revision.txt'); git(admin,'commit','-qm','advance')
 check_git(False)
 print('PASS: real Git commits; protected admin checkout; clean installer paths; matching revision; mismatch and dirty-tree rejection; unrelated local data allowed')

# Regression #006: actual shared verification function, stdout/stderr, whitespace,
# default and alternate users, failures, wrong timeout/session and conflicting values.
for user in ('MOTUS_USER','motus-user'):
 for stream in (1,2):
  for indent in ('','  ','\t'):
   fixture=f'   [Seat:*]\n{indent}B  autologin-user={user}\n{indent}B  autologin-user-timeout=0\n{indent}B  autologin-session=rpd-labwc\nSources:\nB  /etc/lightdm/lightdm.conf\n'
   def verify(config, expected=True, rc=0):
    command='source "$1"; sudo(){ printf "%s" "$FIXTURE" >&"$STREAM"; return "$MOCK_RC"; }; motus_verify_lightdm "$2"'
    result=subprocess.run(['bash','-c',command,'_',str(root/'Rpi5-InstallCommon.sh'),user],env={**os.environ,'FIXTURE':config,'STREAM':str(stream),'MOCK_RC':str(rc)},capture_output=True,text=True)
    assert (result.returncode==0)==expected,(result.stdout,result.stderr)
   verify(fixture); verify('',False); verify(fixture,False,1)
   verify(fixture.replace('autologin-user='+user,'autologin-user=admin'),False)
   verify(fixture.replace('timeout=0','timeout=10'),False)
   verify(fixture.replace('session=rpd-labwc','session=other'),False)
   verify(fixture+'A  autologin-user=admin\n',False)
print('PASS: LightDM effective verification, stdout/stderr, whitespace, both usernames, missing/wrong/conflicting settings, failed command')
# Regression #005: run exact embedded launcher writer in isolated homes, no sudo.
body=next(body for name,body in blocks if name=='Rpi5-InstallSystem.sh' and "target=desktop/'Firefox.desktop'" in body)
with tempfile.TemporaryDirectory() as t:
 for account in ('admin','motus-user'):
  home=pathlib.Path(t)/account; home.mkdir(); env={**os.environ,'HOME':str(home)}
  target=home/'Desktop/Firefox.desktop'
  for executable in ('/usr/bin/firefox','/usr/bin/firefox-esr'):
   subprocess.run(['python3','-c',body,executable],env=env,check=True)
   assert target.stat().st_mode & 0o111 and 'Exec='+executable+' %u' in target.read_text()
   assert 'quick_exec = 1' in (home/'.config/pcmanfm/default/pcmanfm.conf').read_text()
  assert 'Exec=/usr/bin/firefox %u' in target.with_name(target.name+'.pre-motus.bak').read_text()
print('PASS: Firefox launcher generation for both homes, ESR alternative, executable bit, quick_exec and backup')

# Regression #003: current menu uses S3 Always Off, NOT S2 Autodetect.
with tempfile.TemporaryDirectory() as t:
 fixture=pathlib.Path(t)/'raspi-config'
 for off in ('S3','S7'):
  fixture.write_text('do_squeekboard() {\n  "S1 Always On" "On-screen keyboard always enabled"\n  "S2 Autodetect" "On-screen keyboard enabled if touch device found"\n  "'+off+' Always Off" "On-screen keyboard disabled"\n}\n')
  result=subprocess.check_output(['bash','-c','source "$1"; motus_osk_off_choice "$2"','_',str(root/'Rpi5-InstallCommon.sh'),str(fixture)],text=True).strip()
  assert result==off
 fixture.write_text('do_squeekboard() {\n  "S2 Autodetect" "On-screen keyboard enabled if touch device found"\n}\n')
 assert not subprocess.check_output(['bash','-c','source "$1"; motus_osk_off_choice "$2"','_',str(root/'Rpi5-InstallCommon.sh'),str(fixture)],text=True).strip()
print('PASS: on-screen keyboard menu selector (Always Off, changed menu numbering, no unsafe fallback)')
