#!/usr/bin/env python3
"""Exercise H Chat's route/Start composition without opening hardware or apps."""
from __future__ import annotations
import copy
import sys
sys.dont_write_bytecode=True
import importlib.util
from pathlib import Path
spec=importlib.util.spec_from_file_location('prepare_source',(Path(__file__).with_name('prepare-source-next.py') if Path(__file__).with_name('prepare-source-next.py').exists() else Path(__file__).with_name('prepare-source.py')))
module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
module.HEADSET_ADDRESS='02-00-00-00-00-aa'
module.HEADSET_OUTPUT_UID=module.HEADSET_ADDRESS+':output'
module.HEADSET_INPUT_UID=module.HEADSET_ADDRESS+':input'
class Fake:
    def __init__(self):
        self.routes={kind:{'uid':uid,'name':uid} for kind,uid in [('input','user-mic'),('output','sonos'),('system','alerts')]}
        self.state={'ok':True,'state':'stopped','running':False,'busy':False,'ownsMonitorMute':False,'inputAccess':True,'accessibilityAccess':True,'preferredMuteMonitors':True}
        self.calls=[];self.metadata=True;self.start_failure=False;self.lost_ack=False;self.other_output=False;self.switch_failure=False;self.mic_change=False;self.switch_throws=False;self.lost_busy=False
    def current(self,kind):return copy.deepcopy(self.routes[kind])
    def source_output(self):return {'uid':'scarlett','name':'Scarlett 18i8 USB'}
    def ensure_app(self):self.calls.append('ensure-app');return dict(self.state)
    def relay(self,command,flags=None):
        self.calls.append((command,flags))
        if command=='status':return dict(self.state)
        if command=='verify':return {'ok':self.routes['output']['uid']=='scarlett','state':'verified_metadata' if self.metadata else 'unavailable','sourceDefault':self.routes['output']['uid']=='scarlett'}
        if command=='start':
            if self.other_output:self.routes['output']['uid']='new-user-output'
            if not self.start_failure:self.state.update(state='running',running=True)
            if self.lost_busy:self.state.update(busy=True,running=False)
            if self.lost_ack:raise module.PreparationError('lost ack')
            return dict(self.state,ok=not self.start_failure)
        raise AssertionError(command)
    def switch(self):
        self.calls.append('switch');self.routes['output']={'uid':'scarlett','name':'Scarlett'}
        if self.mic_change:self.routes['input']['uid']='new-user-mic'
        if self.switch_throws:raise module.PreparationError('write succeeded, readback failed')
        return {'status':'failed' if self.switch_failure or self.mic_change else 'ok','output_verified':True}
    def restore_output(self,old,owned):
        self.calls.append('recovery-check')
        return module.Backend.restore_output(self,old,owned)

def check(case,expected):
    f=Fake();case(f);r=module.prepare_and_start(f,['--mute-monitors']);expected(f,r)
    return f,r
f=Fake();r=module.prepare_and_start(f,['--mute-monitors']);assert r['ok'] and r['state']=='running' and r['preparedSource'];assert f.routes['input']['uid']=='user-mic' and f.routes['system']['uid']=='alerts';assert sum(c==('start',['--mute-monitors']) for c in f.calls)==1
f=Fake();before=copy.deepcopy(f.routes);r=module.prepare_and_start(f,[],True);assert r['ok'] and not r['sent'] and f.routes==before and 'switch' not in f.calls
for field in ('inputAccess','accessibilityAccess'):
 f=Fake();f.state[field]=False;r=module.prepare_and_start(f,['--mute-monitors']);assert not r['ok'] and 'switch' not in f.calls
f=Fake();f.metadata=False;r=module.prepare_and_start(f,[]);assert not r['ok'] and 'switch' not in f.calls
for attr in ('start_failure','switch_failure'):
 f=Fake();setattr(f,attr,True);r=module.prepare_and_start(f,[]);assert not r['ok'] and f.routes['output']['uid']=='scarlett' and r['outputRecovery']=='kept_scarlett_no_safe_rollback'
f=Fake();f.start_failure=True;f.other_output=True;r=module.prepare_and_start(f,[]);assert not r['ok'] and f.routes['output']['uid']=='new-user-output' and r['outputRecovery']=='preserved_newer_output'
f=Fake();f.lost_ack=True;r=module.prepare_and_start(f,[]);assert r['ok'] and r['state']=='running' and sum(c==('start',[]) for c in f.calls)==1
f=Fake();f.mic_change=True;r=module.prepare_and_start(f,[]);assert not r['ok'] and f.routes['input']['uid']=='new-user-mic' and f.routes['output']['uid']=='scarlett'
f=Fake();f.state.update(running=True,state='running');f.routes['output']['uid']='scarlett';r=module.prepare_and_start(f,[]);assert r['ok'] and 'switch' not in f.calls
f=Fake();f.state['busy']=True;r=module.prepare_and_start(f,[]);assert not r['ok'] and 'switch' not in f.calls
f=Fake();f.switch_throws=True;r=module.prepare_and_start(f,[]);assert not r['ok'] and f.routes['output']['uid']=='scarlett'
f=Fake();f.lost_ack=True;f.lost_busy=True;r=module.prepare_and_start(f,[]);assert not r['ok'] and r['state']=='unknown' and f.routes['output']['uid']=='scarlett' and 'recovery-check' not in f.calls
print('PASS source preparation: Sonos to Scarlett then one Start; existing source; permission/device/busy refusal; dry-run no writes; failure leaves Scarlett without rollback writes; newer routes/mic preserved; lost acknowledgement no duplicate Start')

# Exercise the actual Backend recovery method against a router where selecting
# EPOS automatically takes over both microphone and alerts. A raw output write
# would fail this test even if it successfully selected the old output.
class DuplexTakeoverRouter:
    def __init__(self):
        self.routes={'output':{'uid':'scarlett'},'input':{'uid':'new-deliberate-mic'},'system':{'uid':'new-deliberate-alerts'}}
        self.writes=[]
    def current(self,kind):return copy.deepcopy(self.routes[kind])
    def devices(self,kind):return [{'uid':'epos:output','name':'EPOS IMPACT 500'}]
    def select(self,kind,device):
        self.writes.append((kind,device['uid']))
        self.routes[kind]=device
        if kind=='output':
            self.routes['input']={'uid':'epos:input'}
            self.routes['system']={'uid':'epos:output'}
backend=module.Backend.__new__(module.Backend)
backend.router=DuplexTakeoverRouter()
backend.deadline=module.time.monotonic()+24
before=copy.deepcopy(backend.router.routes)
recovery=backend.restore_output({'uid':'epos:output','name':'EPOS IMPACT 500'},'scarlett')
assert recovery=='kept_scarlett_no_safe_rollback'
assert backend.router.routes==before and backend.router.writes==[]
backend.router.routes['output']={'uid':'new-deliberate-output'}
before=copy.deepcopy(backend.router.routes)
assert backend.restore_output({'uid':'epos:output'},'scarlett')=='preserved_newer_output'
assert backend.router.routes==before and backend.router.writes==[]
print('PASS actual Backend recovery: simulated EPOS output selection would take over mic/alerts; no output write occurs; current deliberate mic/alerts and newer output are preserved')

# Use the real macOS kqueue but a fake app launcher and command responder.
# This covers startup when the app is absent without launching a fixture app,
# opening audio, probing permissions or modifying any real socket directory.
import tempfile
from unittest.mock import patch
with tempfile.TemporaryDirectory(prefix='relay-startup-') as temporary:
    home=Path(temporary)
    directory=home/'Library/Application Support/ScarlettEPOSRelay'
    directory.mkdir(parents=True)
    backend=module.Backend.__new__(module.Backend)
    backend.root=home/'fake-app-root'
    backend.deadline=module.time.monotonic()+10
    queries=[]
    def fake_status(command, flags=None):
        queries.append(command)
        return {'ok':True,'state':'stopped',**({'inputAccess':True} if len(queries)>=3 else {})}
    def fake_open(arguments, **kwargs):
        assert arguments[0:2]==['/usr/bin/open','-g']
        (directory/'test-socket-created').touch()
    backend.relay=fake_status
    with patch.object(module.Path,'home',return_value=home),patch.object(module.subprocess,'run',side_effect=fake_open):
        assert backend.ensure_app()['inputAccess'] is True
    assert queries==['status','status','status']
print('PASS absent-app startup: real kqueue event and close, mocked background launch, zero live app/audio actions')

# The legacy forwarder runs a CLI on import. Model that exact boundary while
# intercepting runpy before it can execute a CLI or any routing action.
with tempfile.TemporaryDirectory(prefix='relay-import-') as temporary:
    root=Path(temporary)
    legacy=root/'legacy-forwarder.py'
    legacy.write_text("import runpy\nrunpy.run_path('legacy-cli', run_name='__main__')\n")
    with patch.object(module,'ROUTER_SOURCE',legacy),patch('runpy.run_path',side_effect=SystemExit(2)) as invoked:
        try:module.Backend(root);raise AssertionError('CLI forwarder accepted as a library')
        except module.PreparationError as error:assert 'command-line entry point' in str(error)
        invoked.assert_called_once_with('legacy-cli',run_name='__main__')

# Import the real canonical owner with a private temporary configuration. No
# process may execute during construction; a second construction must see edits
# to the external config instead of stale constants or copied personal settings.
if module.ROUTER_SOURCE.is_file():
    with tempfile.TemporaryDirectory(prefix='relay-config-') as temporary:
        root=Path(temporary);config=root/'state/switch-audio-output/audio-output.json';config.parent.mkdir(parents=True)
        for name in ['Fixture Scarlett A','Fixture Scarlett B']:
            raw=module.json.dumps({'devices':{'default':name},'bluetooth_addresses':{'Fixture headset':'02-00-00-00-00-02'}})
            config.write_text(raw)
            with patch.dict(module.os.environ,{'CODEX_HOME':str(root)}),patch.object(module.subprocess,'run',side_effect=AssertionError('Import/config load executed a process')):
                backend=module.Backend(root)
            globals_=backend.router.find.__globals__
            assert globals_['resolve_target']('scarlett')==name
            assert globals_['BLUETOOTH_ADDRESSES']=={'Fixture headset':'02-00-00-00-00-02'}
            assert config.read_text()==raw
    print('PASS legacy-forwarder SystemExit becomes a clear error; canonical import runs no CLI and reloads external config')

else:
    with tempfile.TemporaryDirectory() as root:
        try:module.Backend(Path(root));raise AssertionError('missing router accepted')
        except module.PreparationError as error:assert 'Optional output router unavailable' in str(error)
    print('PASS standalone build without the optional output router')

# Held USB migration must leave the installed Bluetooth preparation behavior.
from types import SimpleNamespace
class ConnectionRouter:
    bluetooth='/fake/blueutil'
    def __init__(self):
        self.routes={kind:{'uid':uid,'name':uid} for kind,uid in [('input','chosen-mic'),('output','kitchen'),('system','chosen-alerts')]}
        self.saved=copy.deepcopy(self.routes);self.writes=[]
    def current(self,kind):return copy.deepcopy(self.routes[kind])
    def devices(self,kind):return [self.saved['input']] if kind=='input' else [self.saved['output'],self.saved['system']]
    def restore(self,kind,saved):self.writes.append((kind,saved['uid']));self.routes[kind]=saved
for mode in ['success','new-choice','unreachable']:
    backend=module.Backend.__new__(module.Backend);backend.router=ConnectionRouter();backend.deadline=module.time.monotonic()+24
    old=copy.deepcopy(backend.router.routes);connected=False;calls=[]
    def command(arguments,**kwargs):
        global connected
        calls.append(arguments[1])
        if arguments[1]=='--connect':
            if mode=='unreachable':raise module.subprocess.CalledProcessError(1,arguments)
            connected=True
            backend.router.routes['output']={'uid':module.HEADSET_OUTPUT_UID}
            backend.router.routes['system']={'uid':module.HEADSET_OUTPUT_UID}
            backend.router.routes['input']={'uid':'new-user-mic' if mode=='new-choice' else module.HEADSET_INPUT_UID}
            return SimpleNamespace(stdout='',returncode=0)
        return SimpleNamespace(stdout=module.json.dumps({'name':'EPOS IMPACT 500','address':module.HEADSET_ADDRESS,'paired':True,'connected':connected}),returncode=0)
    with patch.object(module.subprocess,'run',side_effect=command):
        if mode=='success':assert backend.connect_headset(old) is True
        else:
            try:backend.connect_headset(old);raise AssertionError('failure expected')
            except module.PreparationError:pass
    assert calls.count('--connect')==1
    if mode=='success':assert backend.router.routes['input']==old['input'] and backend.router.routes['system']==old['system']
    if mode=='new-choice':assert backend.router.routes['input']['uid']=='new-user-mic' and backend.router.routes['system']==old['system']
    if mode=='unreachable':assert backend.router.routes==old and backend.router.writes==[]
class AutoPrepareFake(Fake):
    def __init__(self):
        super().__init__();self.state['destinationAvailability']='unavailable';self.metadata=False;self.connected=False
    def headset_info(self):return {'connected':self.connected}
    def connect_headset(self,old):self.calls.append('connect');self.connected=True;self.metadata=True;return True
    def preserve_connection_routes(self,old):pass
f=AutoPrepareFake();r=module.prepare_and_start(f,[]);assert r['ok'] and r['connectedHeadset'] and f.calls.count('connect')==1 and f.calls.count(('start',[]))==1
f=AutoPrepareFake();r=module.prepare_and_start(f,[],True);assert r['ok'] and r['wouldConnectHeadset'] and 'connect' not in f.calls
print('PASS restored Bluetooth one-connect preparation, no-retry failure, and microphone/alert preservation')

# Missing headset metadata must not imply that an already-selected Scarlett
# needs switching during a read-only dry run. — GPT-6.1 Sol
class MissingHeadset(Fake):
    def __init__(self):
        super().__init__();self.state['destinationAvailability']='unavailable'
    def relay(self,command,flags=None):
        return {'ok':False,'state':'unavailable'} if command=='verify' else super().relay(command,flags)
    def headset_info(self):return {'connected':False}
for already_selected in [False,True]:
    f=MissingHeadset()
    if already_selected:f.routes['output']=f.source_output()
    before=copy.deepcopy(f.routes);r=module.prepare_and_start(f,[],True)
    assert r['ok'] and not r['sent'] and r['wouldConnectHeadset']
    assert r['wouldPrepareSource']==(not already_selected) and f.routes==before and 'switch' not in f.calls
print('PASS disconnected-headset dry-run reports actual current source without connecting or switching')

# Explicit USB never connects Bluetooth; bare Headset uses the native saved choice. — GPT-6.1 Sol
for explicit in ['usb',None]:
 f=Fake();f.state.update(preferredDestination='usb',destinationAvailability='available')
 r=module.prepare_and_start(f,[],False,explicit)
 expected=['--destination','usb'] if explicit else []
 assert r['ok'] and ('start',expected) in f.calls and not r['connectedHeadset']
f=Fake();f.metadata=False;f.state.update(preferredDestination='usb',destinationAvailability='unavailable')
r=module.prepare_and_start(f,[],False);assert not r['ok'] and 'switch' not in f.calls
print('PASS explicit USB flags and saved USB choice; absent USB never connects Bluetooth or changes routes')

# Preview the native idle-link check without starting streams or connecting
# anything from Python. Found and fixed by GPT-6.3 Astra.
class USBPreview(Fake):
    def relay(self, command: str, flags: list[str] | None = None) -> dict:
        result = super().relay(command, flags)
        if command == 'verify':
            result['usbBluetoothPlan'] = 'would_disconnect'
        return result

for choice in ('usb', None, 'bluetooth'):
    fake = USBPreview()
    fake.state['preferredDestination'] = 'usb'
    before = copy.deepcopy(fake.routes)
    receipt = module.prepare_and_start(fake, [], True, choice)
    assert receipt['usbBluetoothPlan'] == ('not_applicable' if choice == 'bluetooth' else 'would_disconnect')
    assert not receipt['sent'] and fake.routes == before
    assert [call[0] for call in fake.calls] == ['status', 'verify']
print('PASS USB dry-run reports native plan, no command sent, explicit Bluetooth untouched')

class Snapshot(Fake):
    def __init__(self, change=None, when=2):
        super().__init__()
        self.routes['output']=self.source_output()
        self.change,self.when,self.checks=change,when,0
    def current(self,kind):
        if self.change=='output' and self.checks==3:
            return super().current(kind)
        raise AssertionError('Unexpected extra process for '+kind)
    def relay(self,command,flags=None):
        if command=='verify':
            assert '--current-routes' in flags
            self.checks+=1
            if self.change and self.checks==self.when:self.routes[self.change]['uid']='new-choice'
        r=super().relay(command,flags)
        if command=='verify':r['currentRoutes']=copy.deepcopy(self.routes)
        return r

f=Snapshot()
r=module.prepare_and_start(f,['--mute-monitors'])
assert r['ok'] and r['inputPreserved'] and r['alertsPreserved'] and f.checks==3
assert f.calls.count(('start',['--mute-monitors']))==1 and 'switch' not in f.calls
for route in ('input','output','system'):
    f=Snapshot(route)
    r=module.prepare_and_start(f,[])
    assert not r['ok'] and ('start',[]) not in f.calls and 'switch' not in f.calls
    f=Snapshot(route,3)
    r=module.prepare_and_start(f,[])
    assert not r['ok'] and r['state']=='unknown' and f.calls.count(('start',[]))==1
assert module.current_routes({'sourceDefault':True,'currentRoutes':{'input':{}}}) is None
print('PASS current route snapshots, single Start, manual changes before and after Start')
