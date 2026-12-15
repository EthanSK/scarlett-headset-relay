#!/usr/bin/env python3
"""Run the real CLI/parser/socket/handler with fake audio in a private process."""
import json, os, pathlib, socket, subprocess, sys, tempfile, time, uuid
binary=pathlib.Path(sys.argv[1]).resolve()
prefs_test=pathlib.Path(sys.argv[2]).resolve()
suite='com.ethansk.ScarlettEPOSRelay.fixture.command-'+str(uuid.uuid4())
# Unix-domain sockets have a short path limit; only this private socket uses /tmp.
with tempfile.TemporaryDirectory(prefix='sr-',dir='/tmp') as folder:
    env=dict(os.environ, RELAY_TEST_CONTROL_DIRECTORY=folder)
    server=None
    def launch():
        global server
        stale=pathlib.Path(folder)/'control.sock'
        if stale.exists():stale.unlink()
        server=subprocess.Popen([str(binary),'--ui-fixture','--fixture-session','--fixture-control','--fixture-headless','--fixture-settings',suite],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
        deadline=time.monotonic()+8
        while time.monotonic()<deadline:
            if server.poll() is not None:raise RuntimeError(server.stderr.read().decode())
            try:
                with socket.socket(socket.AF_UNIX) as s:s.connect(str(stale))
                return
            except OSError:time.sleep(.01)
        raise RuntimeError('isolated server did not start')
    def close():
        global server
        if server:
            server.terminate()
            try:server.wait(timeout=3)
            except subprocess.TimeoutExpired:server.kill();server.wait()
            server=None
    def command(*args, code=0):
        assert server and server.poll() is None
        p=subprocess.run([str(binary),'--command',*args],env=env,capture_output=True,text=True,timeout=10)
        assert p.returncode==code,(args,p.returncode,p.stdout,p.stderr)
        return json.loads(p.stdout) if p.stdout.strip() else None
    def started(expected, *flags):
        r=command('start',*flags)
        assert r['running'] and r['muteMonitors']==expected,r
        assert not r['outputActive'] and r['captureFrames']==0,r
        return r
    try:
        launch()
        assert not command('status')['preferredMuteMonitors']
        started(False);command('stop')
        command('mute','on');r=started(True);assert r['preferredMuteMonitors']
        assert started(True)['preferredMuteMonitors']
        command('start','--no-mute-monitors',code=1) # refuses a different active mode
        command('stop');assert command('status')['preferredMuteMonitors']
        close();launch();r=started(True);assert r['preferredMuteMonitors'];command('stop')
        r=started(False,'--no-mute-monitors');assert r['preferredMuteMonitors'];command('stop')
        r=started(True,'--mute-monitors');assert r['preferredMuteMonitors'];command('stop')
        command('mute','off');close();launch();r=started(False);assert not r['preferredMuteMonitors'];command('stop')
        r=started(True,'--mute-monitors');assert not r['preferredMuteMonitors'];command('stop')
        r=started(False);assert not r['preferredMuteMonitors'];command('stop')
        command('gain','-8');close();launch();assert command('status')['gainDB']==-8
        command('start','--mute-monitors','--no-mute-monitors',code=64)
        assert not command('status')['running']
        command('destination','usb');r=command('status');assert r['preferredDestination']=='usb' and r['gainDB']==-12 and not r['running']
        command('gain','5');command('destination','bluetooth');assert command('status')['gainDB']==-8
        r=started(False,'--destination','usb');assert r['activeDestination']=='usb' and r['preferredDestination']=='usb' and r['gainDB']==5
        command('destination','bluetooth');r=command('status');assert r['running'] and r['activeDestination']=='bluetooth' and r['gainDB']==-8
        command('start','--destination','usb');r=command('status');assert r['running'] and r['activeDestination']=='usb' and r['gainDB']==5
        command('start','--destination','usb');assert command('status')['gainDB']==5
        command('stop');close();launch();r=command('status');assert not r['running'] and r['preferredDestination']=='usb' and r['gainDB']==5
        r=started(False);assert r['activeDestination']=='usb';command('stop')
        command('destination','other',code=64);command('start','--destination','other',code=64)
        command('start','--destination','usb','--destination','bluetooth',code=64)
        assert command('status')['preferredDestination']=='usb'
        print('PASS native destination menu/CLI owner: saved USB, bare Start, explicit live switch, same-choice idempotence, separate gain, relaunch stopped, invalid choice refusal; zero audio frames')
        print('PASS real CLI/socket command path: fresh-process saved on/off, explicit on/off overrides, idempotence, conflicting mode rejection, Stop persistence, gain restoration; zero audio frames')
    finally:
        close()
        subprocess.run([str(prefs_test),'invalid',suite],env=env,stdout=subprocess.DEVNULL,check=True)
