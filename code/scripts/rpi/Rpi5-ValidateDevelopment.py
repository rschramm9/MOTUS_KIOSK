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

# v018: actual validation and prompt loops (no account, sudo or system changes).
helper=root/'Rpi5-InstallCommon.sh'
def bash_test(command,*args,stdin=None):
 return subprocess.run(['bash','-c','source "$1"; shift; '+command,'_',str(helper),*args],input=stdin,capture_output=True,text=True)
for value in ('Ab01','123456789012','aB-_','-123','____','FINLEY','Ankeny_01'):
 assert bash_test('motus_valid_kiosk_name "$1"',value).returncode==0,value
for value in ('','abc','1234567890123','ABC D',' abcD','abcD ','café','abc/','abc.','abc\nD','abcd$'):
 assert bash_test('motus_valid_kiosk_name "$1"',value).returncode!=0,value
for value in ('admin@example.org','First.Last+Kiosk@sub.example.org','a_b@my-domain.net','x%tag@EXAMPLE.COM'):
 assert bash_test('motus_valid_email "$1"',value).returncode==0,value
for value in ('','x','a@b','a@@example.org','a b@example.org','a@example..org','a@-example.org','a@example-.org','.a@example.org','a.@example.org','a..b@example.org','a@example.123','a@example.org ','a"@example.org','a#b@example.org','a=b@example.org','a@éxample.org','a'*65+'@example.org','a@'+'b'*64+'.org'):
 assert bash_test('motus_valid_email "$1"',value).returncode!=0,value
print('PASS: ASCII kiosk-name boundaries and common email-format validation')
p=bash_test('motus_prompt_kiosk_identity && printf "RESULT:%s|%s\\n" "$KIOSK_NAME" "$KIOSK_ADMIN_EMAIL"',stdin='abc\n bad\nFINLEY-1\nbad\nbad\nAdmin@example.org\nadmin@example.org\nAdmin@example.org\nAdmin@example.org\n')
assert p.returncode==0 and p.stdout.count('Invalid kiosk name')==2 and 'Invalid email format' in p.stdout and 'Email addresses do not match' in p.stdout and 'RESULT:FINLEY-1|Admin@example.org' in p.stdout,p
assert bash_test('motus_prompt_kiosk_identity',stdin='FINLEY\n').returncode!=0
print('PASS: prompt retries, exact case-sensitive email confirmation, cancellation on EOF')
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); cfg=t/'motus-kiosk'; cfg.mkdir(); conf=cfg/'install.conf'; conf.touch(); conf.chmod(0o644)
 local_helper=t/'helper.sh'; local_helper.write_text(helper.read_text().replace('/etc/motus-kiosk',str(cfg)).replace('[[ $owner == 0',f'[[ $owner == {os.getuid()}'))
 def load(contents,require=True):
  conf.write_text(contents)
  command='source "$1"; motus_read_config && '+('motus_require_kiosk_identity && ' if require else '')+'printf "%s|%s|%s\\n" "$KIOSK_USER" "$KIOSK_NAME" "$KIOSK_ADMIN_EMAIL"'
  return subprocess.run(['bash','-c',command,'_',str(local_helper)],capture_output=True,text=True)
 good='KIOSK_USER=motus-user\nKIOSK_NAME=FINLEY-1\nKIOSK_ADMIN_EMAIL=Admin+tag@example.org\n'
 result=load(good); assert result.returncode==0 and result.stdout.strip()=='motus-user|FINLEY-1|Admin+tag@example.org',result
 legacy='KIOSK_USER=motus-user\n'; assert load(legacy,False).returncode==0 and load(legacy).returncode!=0
 for bad in (good+'KIOSK_NAME=OTHER\n',good.replace('FINLEY-1','../x'),good.replace('Admin+tag@example.org','bad'),good.replace('KIOSK_ADMIN_EMAIL','UNKNOWN'),good.replace('KIOSK_NAME=FINLEY-1\n',''),good+'\n',good.replace('FINLEY-1','$(touch /tmp/motus_bad)')):
  assert load(bad).returncode!=0,bad
 conf.chmod(0o666); assert load(good).returncode!=0
print('PASS: new three-field persistent config, legacy maintenance compatibility, strict invalid/unsafe config rejection')
# Run the exact embedded prepare/verify code against disposable fixture kiosks.
body=next(body for name,body in blocks if name=='Rpi5-InstallSystem.sh' and 'def verify_kiosk()' in body)
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); app=t/'project'; template=app/'kiosks/DEFAULT'; template.mkdir(parents=True); (template/'data/cache').mkdir(parents=True)
 original=b'# test\r\nAdminContact="your_email@your_email.com"\r\nOther="Keep me"\r\n'
 (template/'kiosk.cfg').write_bytes(original); (template/'data/cache/fixture').write_text('cache')
 kiosks=t/'Documents/kiosks'; name='-Ab_123'; email='Admin+tag@example.org'; target=kiosks/name; startup=app/'startup.cfg'
 def configure(mode,expected=True,mail=email,kiosk=name):
  p=subprocess.run(['python3','-c',body,mode,str(app),str(kiosks),kiosk,mail],capture_output=True,text=True)
  assert (p.returncode==0)==expected,(p.stdout,p.stderr)
 configure('verify',False); assert not kiosks.exists() and not startup.exists()
 configure('prepare'); assert (template/'kiosk.cfg').read_bytes()==original
 expected_cfg=original.replace(b'your_email@your_email.com',email.encode()); assert (target/'kiosk.cfg').read_bytes()==expected_cfg
 assert startup.read_text()==f'KiosksPath="{kiosks}"\nStartKiosk="{name}"\nKioskCfgFile="kiosk.cfg"\n'
 assert (target/'data/cache/fixture').read_text()=='cache'
 (target/'custom.txt').write_text('preserve'); configure('prepare'); configure('verify'); assert (target/'custom.txt').read_text()=='preserve'
 configure('prepare',False,mail='other@example.org'); assert (target/'kiosk.cfg').read_bytes()==expected_cfg
 saved=startup.read_text(); startup.write_text(saved+'StartKiosk="OTHER"\n'); configure('prepare',False); configure('verify',False); assert startup.read_text()==saved+'StartKiosk="OTHER"\n'
 startup.unlink(); configure('prepare'); assert startup.read_text()==saved
 startup.unlink(); (template/'kiosk.cfg').write_bytes(b'Other=1\n'); configure('prepare',False,kiosk='OTHER'); assert not (kiosks/'OTHER').exists() and not startup.exists()
 (template/'kiosk.cfg').write_bytes(original+original); configure('prepare',False,kiosk='OTHER'); assert not (kiosks/'OTHER').exists()
 (template/'kiosk.cfg').write_bytes(original); (kiosks/'OTHER').symlink_to(target, target_is_directory=True); configure('prepare',False,kiosk='OTHER'); assert (kiosks/'OTHER').is_symlink()
print('PASS: named DEFAULT clone, exact AdminContact replacement, startup selection, cache copy, rerun preservation, verification, conflict and bad-template rejection')

# v019: exercise the actual standalone bootstrap against a local bare Git remote.
# Only platform probes and privileged/package commands are replaced; Git is real.
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); seed=t/'seed'; seed.mkdir(); remote=t/'remote.git'
 def git19(path,*args):
  return subprocess.check_output(['git','-C',str(path),*args],text=True).strip()
 git19(seed,'init','-q','-b','main'); git19(seed,'config','user.name','Fixture'); git19(seed,'config','user.email','fixture@example.invalid')
 scripts=seed/'code/scripts/rpi'; scripts.mkdir(parents=True)
 import shutil
 for f in [*root.glob('Rpi5-*'), *root.glob('MotusKiosk*.png')]:
  if f.is_file(): shutil.copy2(f,scripts/f.name)
 boot=(root/'Rpi5-Bootstrap.sh').read_text(); boot=boot.replace('REPO=https://github.com/rschramm9/MOTUS_KIOSK.git',f'REPO={remote.as_uri()}')
 model=t/'model'; model.write_text('Raspberry Pi 5 Model B'); osfile=t/'os-release'; osfile.write_text('VERSION_CODENAME=trixie\n')
 boot=boot.replace('/proc/device-tree/model',str(model)).replace('/etc/os-release',str(osfile))
 mocks='''
id(){ case "$1" in -un) echo "${TEST_USER:-admin}";; -u) echo 1000;; esac; }
uname(){ echo "${TEST_ARCH:-aarch64}"; }
sudo(){ case "$1" in -v) return 0;; apt-get) [[ ${TEST_FAIL:-} != apt || $* != *update* ]];; systemctl) [[ ${TEST_FAIL:-} != enable ]];; *) return 1;; esac; }
systemctl(){ [[ ${TEST_FAIL:-} != avahi ]]; }
dpkg-query(){ echo 'install ok installed'; }
setfacl(){ :; }
getfacl(){ :; }
'''
 boot=boot.replace('SECONDS=0','SECONDS=0\n'+mocks,1)
 (scripts/'Rpi5-Bootstrap.sh').write_text(boot)
 git19(seed,'add','.'); git19(seed,'commit','-qm','fixture'); subprocess.run(['git','clone','-q','--bare',str(seed),str(remote)],check=True); git19(remote,'config','uploadpack.allowFilter','true')
 downloaded=t/'bootstrap.sh'; downloaded.write_text(boot)
 def exercise(label,expected,needle,extra=None,existing=False,answer='yes\n',different=False):
  home=t/label; home.mkdir(); dest=home/'Projects/MOTUS_KIOSK'
  if existing: dest.mkdir(parents=True); (dest/'keep').write_text('untouched')
  script=downloaded
  if different: script=t/'different.sh'; script.write_text(boot+'\n# different\n')
  p=subprocess.run(['bash',str(script)],input=answer,text=True,capture_output=True,env={**os.environ,'HOME':str(home),**(extra or {})})
  output=p.stdout+p.stderr
  assert (p.returncode==0)==expected and needle in output,(label,output)
  assert ('BOOTSTRAP SUCCESS' in output)==expected and ('NEXT (Section 2.2)' in output)==expected
  assert 'Elapsed:' in output
  if existing: assert (dest/'keep').read_text()=='untouched'
  if expected: assert dest.stat().st_mode & 0o777==0o700 and git19(dest,'rev-parse','HEAD')==git19(seed,'rev-parse','HEAD')
  return dest
 exercise('success',True,'Git working tree: CLEAN')
 exercise('wrong-user',False,'Run as admin',{'TEST_USER':'root'})
 exercise('wrong-arch',False,'Expected ARM64',{'TEST_ARCH':'x86_64'})
 exercise('existing',False,'Destination already exists',existing=True)
 exercise('decline',False,'Bootstrap not approved',answer='no\n')
 exercise('apt',False,'APT update failed',{'TEST_FAIL':'apt'})
 exercise('enable',False,'Avahi enable/start failed',{'TEST_FAIL':'enable'})
 exercise('avahi',False,'Avahi is not enabled',{'TEST_FAIL':'avahi'})
 exercise('different',False,'Downloaded bootstrap differs',different=True)
 remote.rename(t/'unavailable.git'); dest=exercise('clone-failure',False,'Git clone failed'); assert dest.is_dir()
print('PASS: v019 real local sparse clone, clean revision, 700 mode; wrong user/architecture, existing destination, declined approval, APT/Avahi/clone failure and changed bootstrap stop with diagnostics')

# Run exact account-checkout stage in isolated homes using real Git and mocked sudo/ACL.
with tempfile.TemporaryDirectory() as t:
 t=pathlib.Path(t); seed=t/'seed'; seed.mkdir(); remote=t/'remote.git'
 git19(seed,'init','-q','-b','main'); git19(seed,'config','user.name','Fixture'); git19(seed,'config','user.email','fixture@example.invalid')
 for f in ('global.R','server.R','ui.R','kiosks/DEFAULT/kiosk.cfg'):
  p=seed/f; p.parent.mkdir(parents=True,exist_ok=True); p.write_text('fixture')
 git19(seed,'add','.'); git19(seed,'commit','-qm','fixture'); rev=git19(seed,'rev-parse','HEAD'); subprocess.run(['git','clone','-q','--bare',str(seed),str(remote)],check=True)
 stage=(root/'Rpi5-SetupKioskAccount.sh').read_text().split("STEP='application checkout'",1)[1].replace('https://github.com/rschramm9/MOTUS_KIOSK.git',remote.as_uri())
 prefix='''set -Eeuo pipefail
STEP='application checkout'
die(){ echo "ERROR [$STEP]: $*" >&2; exit 1; }
KIOSK_USER=fixture
KIOSK_HOME=$1
APP_DIR=$1/Projects/MOTUS_KIOSK
revision=$2
DIR=$1
sudo(){ if [[ $1 == -v ]]; then return 0; elif [[ $1 == -H ]]; then shift 3; elif [[ $1 == setfacl ]]; then [[ ${TEST_FAIL:-} != acl ]]; return; fi; "$@"; }
id(){ /usr/bin/id -u; }
motus_check_install_revision(){ [[ $(git -C "$APP_DIR" rev-parse HEAD) == "$revision" ]]; }
'''
 def account(label,expected,needle,revision=rev,existing=False,extra=None):
  home=t/label; home.mkdir(); dest=home/'Projects/MOTUS_KIOSK'
  if existing: dest.mkdir(parents=True); (dest/'keep').write_text('keep')
  p=subprocess.run(['bash','-c',prefix+stage,'_',str(home),revision],capture_output=True,text=True,env={**os.environ,**(extra or {})})
  output=p.stdout+p.stderr; assert (p.returncode==0)==expected and needle in output,(label,output)
  assert ('ACCOUNT AND APPLICATION SETUP SUCCESS' in output)==expected
  if existing: assert (dest/'keep').read_text()=='keep'
 account('success',True,'ACCOUNT AND APPLICATION SETUP SUCCESS')
 account('exists',False,'Application destination already exists',existing=True)
 account('revision',False,'Git revision mismatch',revision='0'*40)
 account('acl',False,'Cannot grant admin traversal access',extra={'TEST_FAIL':'acl'})
 remote.rename(t/'unavailable.git'); account('clone',False,'Application clone failed')
print('PASS: v019 full application clone stage, existing destination preservation, revision mismatch, ACL failure and clone failure')

# v020: exact transformation and supervisor fixture, no real desktop or sudo.
import runpy
transform=runpy.run_path(str(root/'Rpi5-ConfigureAutostart.py'))['transform']
stock='/usr/bin/lwrespawn /usr/bin/pcmanfm-pi &\n/usr/bin/lwrespawn /usr/bin/wf-panel-pi &\n/usr/bin/kanshi &\n/usr/bin/lxsession-xdg-autostart\n'
for user in ('motus-user','FIELD_KIOSK'):
 result=transform(stock,user)
 assert transform(result,user)==result and '"'+user+'"' in result
 assert result.endswith('/usr/bin/kanshi &\n/usr/bin/lxsession-xdg-autostart\n')
 for invalid in ('',stock+stock,result.replace(user,'other-user')):
  try: transform(invalid,user)
  except ValueError: pass
  else: raise AssertionError('Unexpected configuration accepted')
print('PASS: v020 system autostart guarded transform, alternate username, preserved services, idempotence and conflict rejection')
import struct
for name in ('Loading','Connecting','Unavailable'):
 png=(root/f'MotusKiosk{name}.png').read_bytes(); assert png[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',png[16:24])==(1920,1080)
print('PASS: v022 three pre-generated PNG signatures and dimensions')
assert (root/'Rpi5-LabwcAutostart.sh').read_text().splitlines()[-1] == '/usr/local/lib/motus-kiosk/Rpi5-KioskAutostart.sh &'
subprocess.run(['sh','-n',str(root/'Rpi5-LabwcAutostart.sh')],check=True)
print('PASS: Labwc wrapper syntax and installed runtime path')
subprocess.run(['python3',str(root/'Rpi5-ValidateSupervisor.py')],check=True)
