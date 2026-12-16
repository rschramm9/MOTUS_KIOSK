import os, pathlib, subprocess, tempfile, time, signal
src=pathlib.Path(__file__).resolve().with_name('Rpi5-KioskAutostart.sh').read_text()
with tempfile.TemporaryDirectory() as d:
 p=pathlib.Path(d); (p/'splash').mkdir()
 for name in ('Loading','Connecting','Unavailable'): (p/'splash'/f'MotusKiosk{name}.png').touch()
 (p/'config').write_text('HttpCheckIntervalSec=1\nHttpTimeoutSec=1\nExtendedLoadingThresholdSec=2\nOutOfServiceThresholdSec=4\nBrowserRestartDelaySec=1\nConsecutiveHttpFailures=2\nBrowserTerminationTimeoutSec=2\n')
 (p/'ready').write_text('0'); (p/'id').write_text('a'*32)
 mocks={
 'logger':'printf "%s\\n" "$*" >> "$T/log"',
 'curl':'if [ "$(cat "$T/ready")" = 1 ]; then printf 200; else printf 000; exit 7; fi',
 'systemctl':'cat "$T/id"',
 'swaybg':'exec sleep 1000',
 'OpenKiosk':'echo $$ >> "$T/browserpids"; while [ ! -e "$T/normalexit" ]; do sleep 0.1; done; exit 0',
 'lwrespawn':'echo "RESTORE $*" >> "$T/log"'
 }
 for n,b in mocks.items():
  f=p/n; f.write_text('#!/bin/sh\n'+b+'\n'); f.chmod(0o755)
 for orig,new in [('/etc/motus-kiosk/startup.conf',p/'config'),('/usr/local/lib/motus-kiosk/splash',p/'splash'),('/bin/OpenKiosk',p/'OpenKiosk'),('/usr/bin/curl',p/'curl'),('/usr/bin/swaybg',p/'swaybg'),('/usr/bin/lwrespawn',p/'lwrespawn')]: src=src.replace(orig,str(new))
 f=p/'supervisor'; f.write_text(src); f.chmod(0o755)
 env=dict(os.environ,T=d,PATH=d+':'+os.environ['PATH'],XDG_RUNTIME_DIR=d)
 def content(n): return (p/n).read_text() if (p/n).exists() else ''
 def waitfor(cond,timeout=15):
  end=time.monotonic()+timeout
  while time.monotonic()<end:
   if cond(): return
   time.sleep(.1)
  raise AssertionError(content('log'))
 def launches(): return content('browserpids').splitlines()
 proc=subprocess.Popen([str(f)],env=env,start_new_session=True)
 try:
  waitfor(lambda:'MotusKioskUnavailable.png' in content('log'))
  assert not launches(); print('PASS delayed startup: loading, connecting, unavailable',flush=True)
  (p/'ready').write_text('1'); waitfor(lambda:len(launches())==1)
  subprocess.run([str(f)],env=env,check=True,timeout=3)
  assert 'Another supervisor' in content('log'); print('PASS single instance',flush=True)
  (p/'ready').write_text('0'); waitfor(lambda:'Shiny unavailable; initiating' in content('log'))
  waitfor(lambda:'Waiting for Shiny HTTP readiness' in content('log').split('Shiny unavailable; initiating')[-1])
  assert len(launches())==1
  (p/'ready').write_text('1'); waitfor(lambda:len(launches())==2); print('PASS runtime outage then automatic recovery',flush=True)
  (p/'id').write_text('b'*32); waitfor(lambda:len(launches())==3); assert 'InvocationID changed' in content('log'); print('PASS healthy service invocation change',flush=True)
  os.kill(int(launches()[-1]),signal.SIGKILL); waitfor(lambda:len(launches())==4); print('PASS unexpected browser exit recovery',flush=True)
  (p/'normalexit').touch(); proc.wait(timeout=8)
  assert proc.returncode==0 and 'Normal exit; restoring desktop' in content('log')
  waitfor(lambda:content('log').count('RESTORE ')==2); print('PASS authorized normal exit / desktop restore',flush=True)
 finally:
  try: os.killpg(proc.pid,signal.SIGKILL)
  except ProcessLookupError: pass
  proc.wait()
