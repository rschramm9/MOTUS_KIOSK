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
ns['subprocess'].check_output=lambda args,**kw: ('11111111-1111-1111-1111-111111111111:802-11-wireless\n22222222-2222-2222-2222-222222222222:802-3-ethernet\n' if args[1]=='-t' else 'yes\n-1\n')
assert list(ns['wifi_profiles']())==[('11111111-1111-1111-1111-111111111111','yes','-1')]
print('PASS: mocked Wi-Fi profile enumeration excludes Ethernet')
wrapper=(root/'Rpi5-BuildCache.sh').read_text()
assert '"$SCRIPT_DIR/../../.."' in wrapper and '*/code/scripts/rpi' in wrapper
assert (root/'../../..').resolve().name=='MOTUS_KIOSK'
print('PASS: new BuildCache relative project path')
