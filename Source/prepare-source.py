#!/usr/bin/env python3
"""Compose the existing output-only router with relay Start for H Chat's Headset action.

Ethan's “Headset” mode means Scarlett feeds Loopback, then the relay sends EPOS.
This helper is opt-in; ordinary relayctl start never changes a system route.
"""
from __future__ import annotations
import argparse
from contextlib import closing
import fcntl
import importlib.util
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time
from typing import Any, Protocol

# Import the library owner, never the legacy CLI forwarder: that forwarder
# executes argument parsing on import. Local device configuration stays external.
ROUTER_SOURCE = Path.home() / '.codex/skills/switch-audio-output/scripts/switch-output.py'

HEADSET_ADDRESS = ''
HEADSET_OUTPUT_UID = HEADSET_ADDRESS + ':output'
HEADSET_INPUT_UID = HEADSET_ADDRESS + ':input'

class PreparationError(Exception):
    pass

class RelayBackend(Protocol):
    def relay(self, command: str, flags: list[str] | None = None) -> dict[str, Any]: ...
    def ensure_app(self) -> dict[str, Any]: ...
    def current(self, kind: str) -> dict[str, Any]: ...
    def source_output(self) -> dict[str, Any]: ...
    def switch(self) -> dict[str, Any]: ...
    def restore_output(self, previous: dict[str, Any], owned_uid: str) -> str: ...

class Backend:
    def __init__(self, root: Path) -> None:
        # H Chat gives commands 30 seconds. Leave room for a bounded recovery
        # and never begin a new Start near that parent deadline.
        self.deadline = time.monotonic() + 24
        if not ROUTER_SOURCE.is_file():
            raise PreparationError('Optional output router unavailable. Select the Scarlett in macOS and use relayctl start.')
        spec = importlib.util.spec_from_file_location('shared_audio_router', ROUTER_SOURCE)
        if spec is None or spec.loader is None:
            raise PreparationError('The installed output router is unavailable')
        module = importlib.util.module_from_spec(spec)
        try:
            spec.loader.exec_module(module)
        except SystemExit as error:
            raise PreparationError('The output routing library unexpectedly ran a command-line entry point') from error
        if not callable(getattr(module, 'Router', None)) or not callable(getattr(module, 'load_local_configuration', None)):
            raise PreparationError('The installed output routing library has an incompatible interface')
        module.load_local_configuration()
        self.router = module.Router(10)
        self.root = root

    def remaining(self, limit: float) -> float:
        remaining = min(limit, self.deadline - time.monotonic())
        if remaining <= 0:
            raise PreparationError('Headset preparation timed out; check relay status')
        return remaining

    def relay(self, command: str, flags: list[str] | None = None) -> dict[str, Any]:
        executable = self.root / 'Scarlett to Headset Relay.app/Contents/MacOS/ScarlettEPOSRelay'
        if command == 'start' and self.deadline - time.monotonic() < 8:
            raise PreparationError('Headset preparation took too long; Start was not sent')
        try:
            limit = 12 if command == 'start' else 4 if flags == ['--wait-for-devices'] else 3
            result = subprocess.run([str(executable), '--command', command, *(flags or [])], capture_output=True, text=True, timeout=self.remaining(limit))
            receipt = json.loads(result.stdout)
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            raise PreparationError(f'Relay {command} acknowledgement unavailable') from error
        if not isinstance(receipt, dict):
            raise PreparationError('Invalid relay acknowledgement')
        receipt['_exitCode'] = result.returncode
        return receipt

    def ensure_app(self) -> dict[str, Any]:
        state = self.relay('status')
        if 'inputAccess' in state:
            return state
        # Background open has no audio effect. Watch the existing private command
        # directory for socket creation rather than polling or issuing Start twice.
        directory = Path.home() / 'Library/Application Support/ScarlettEPOSRelay'
        if not directory.is_dir():
            raise PreparationError('Open the installed relay app once before configuring Headset')
        # The system Python exposes read-only directory opens, which can receive
        # the kqueue notification without requiring Darwin's O_EVTONLY constant.
        # Found and fixed by GPT-6.2 Sol.
        descriptor = os.open(directory, os.O_RDONLY)
        try:
            # kqueue exposes close(), but is not a Python context manager.
            with closing(select.kqueue()) as events:
                event = select.kevent(descriptor, filter=select.KQ_FILTER_VNODE,
                                      flags=select.KQ_EV_ADD | select.KQ_EV_CLEAR,
                                      fflags=select.KQ_NOTE_WRITE)
                events.control([event], 0, 0)
                subprocess.run(['/usr/bin/open', '-g', str(self.root / 'Scarlett to Headset Relay.app'), '--args', '--background'], check=True, timeout=self.remaining(5))
                deadline = min(self.deadline, time.monotonic() + 8)
                while True:
                    state = self.relay('status')
                    if 'inputAccess' in state:
                        return state
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not events.control(None, 1, remaining):
                        raise PreparationError('Relay app startup was not acknowledged')
        finally:
            os.close(descriptor)

    def current(self, kind: str) -> dict[str, Any]:
        self.router.deadline = time.monotonic() + self.remaining(4)
        return self.router.current(kind)

    def switch(self) -> dict[str, Any]:
        if self.deadline - time.monotonic() < 8:
            raise PreparationError('Headset preparation took too long; no output was selected')
        self.router.deadline = time.monotonic() + self.remaining(10)
        return self.router.switch('Scarlett 18i8 USB', False)

    def headset_info(self) -> dict[str, Any]:
        if not HEADSET_ADDRESS:
            raise PreparationError('No direct headset was configured for this build')
        result = subprocess.run([self.router.bluetooth, '--info', HEADSET_ADDRESS, '--format', 'json'], capture_output=True, text=True, check=True, timeout=self.remaining(3))
        info = json.loads(result.stdout)
        if info.get('address', '').lower() != HEADSET_ADDRESS or info.get('name') != 'EPOS IMPACT 500' or info.get('paired') is not True:
            raise PreparationError('The paired EPOS IMPACT 500 could not be verified')
        return info

    def preserve_connection_routes(self, previous: dict[str, Any]) -> None:
        # Preserve the exact pre-connection microphone/alerts; later user choices win.
        current = {kind:self.current(kind) for kind in previous}
        issues = []
        if current['output']['uid'].lower() not in (previous['output']['uid'].lower(), HEADSET_OUTPUT_UID):
            issues.append('Output changed during headset connection; new choice was kept')
        for kind, headset_uid in [('input', HEADSET_INPUT_UID), ('system', HEADSET_OUTPUT_UID)]:
            if current[kind]['uid'] == previous[kind]['uid']:
                continue
            if current[kind]['uid'].lower() != headset_uid:
                issues.append(f'{kind} changed during headset connection; new choice was kept')
                continue
            try:
                self.router.deadline = time.monotonic() + self.remaining(4)
                devices = self.router.devices('input' if kind == 'input' else 'output')
                if not any(device['uid'] == previous[kind]['uid'] for device in devices):
                    raise PreparationError(f'The previous {kind} is unavailable; no substitute was selected')
                if self.current(kind)['uid'].lower() != headset_uid:
                    raise PreparationError(f'{kind} changed before restoration; new choice was kept')
                self.router.restore(kind, previous[kind])
                if self.current(kind)['uid'] != previous[kind]['uid']:
                    raise PreparationError(f'{kind} preservation was not confirmed')
            except Exception as error:
                issues.append(str(error))
        if issues:
            raise PreparationError('; '.join(issues))

    def connect_headset(self, previous: dict[str, Any]) -> bool:
        if self.headset_info().get('connected') is True:
            return False
        try:
            subprocess.run([self.router.bluetooth, '--connect', HEADSET_ADDRESS], capture_output=True, text=True, check=True, timeout=self.remaining(8))
            if self.headset_info().get('connected') is not True:
                raise PreparationError('Turn on EPOS IMPACT 500 and keep it in range; connection was not confirmed')
        except (subprocess.SubprocessError, OSError) as error:
            raise PreparationError('Turn on EPOS IMPACT 500 and keep it in range; connection failed') from error
        finally:
            self.preserve_connection_routes(previous)
        return True

    def source_output(self) -> dict[str, Any]:
        self.router.deadline = time.monotonic() + self.remaining(4)
        output = self.router.find('Scarlett 18i8 USB')
        if output is None:
            raise PreparationError('Scarlett output is unavailable')
        return output

    def restore_output(self, previous: dict[str, Any], owned_uid: str) -> str:
        if self.current('output')['uid'] != owned_uid:
            return 'preserved_newer_output'
        # Selecting a previous duplex output can itself select its microphone.
        # The shared router cannot distinguish EPOS takeover from a new chosen
        # input, so it cannot safely authorize that rollback. Keep Scarlett and
        # report partial failure; write neither output, current mic nor alerts.
        # Found by H Chat's integration review; fixed by GPT-6.1 Sol.
        return 'kept_scarlett_no_safe_rollback'


def failure_receipt(receipt: dict[str, Any], recovery: str) -> dict[str, Any]:
    result = {**receipt, 'ok': False, 'outputRecovery': recovery}
    if recovery == 'kept_scarlett_no_safe_rollback':
        original = result.get('message', 'Headset Start failed')
        result['message'] = f'{original}. Scarlett remains selected; automatic rollback could change the microphone.'
    return result


def current_routes(metadata: dict[str, Any]) -> dict[str, Any] | None:
    """An incomplete snapshot must fall back to the original route checks."""
    routes = metadata.get('currentRoutes')
    if not metadata.get('sourceDefault') or not isinstance(routes, dict):
        return None
    if set(routes) != {'input', 'output', 'system'} or any(
        not isinstance(route, dict) or not route.get('uid') or not route.get('name')
        for route in routes.values()
    ):
        return None
    return routes if routes['output']['name'] == 'Scarlett 18i8 USB' else None


def prepare_and_start(backend: RelayBackend, flags: list[str], dry_run: bool = False, destination: str | None = None) -> dict[str, Any]:
    state = backend.relay('status') if dry_run else backend.ensure_app()
    if state.get('busy') or state.get('ownsMonitorMute') and not state.get('running'):
        return {'ok': False, 'state': 'busy', 'message': 'Relay is finishing an audio change; no output was selected'}
    requested = destination or state.get('preferredDestination', 'bluetooth')
    verify_flags = ['--destination', requested] if destination else []
    start_flags = [*flags, *verify_flags]
    verify_flags = [*verify_flags, '--current-routes']
    metadata = backend.relay('verify', verify_flags)
    needs_connection = requested == 'bluetooth' and metadata.get('state') != 'verified_metadata' and (state.get('destinationAvailability') == 'unavailable' or destination == 'bluetooth')
    if metadata.get('state') != 'verified_metadata' and not needs_connection:
        return {'ok': False, 'state': 'unavailable', 'message': metadata.get('message', 'Relay devices unavailable')}
    snapshot = current_routes(metadata)
    previous = snapshot or {kind: backend.current(kind) for kind in ('input', 'output', 'system')}
    if dry_run:
        would_connect = needs_connection and backend.headset_info().get('connected') is not True
        return {'ok': True, 'state': 'validated', 'sent': False, 'wouldConnectHeadset': would_connect, 'wouldPrepareSource': not snapshot and previous['output']['uid'] != backend.source_output()['uid'],
                'input': previous['input']['name'], 'output': previous['output']['name'], 'system': previous['system']['name'],
                'usbBluetoothPlan': metadata.get('usbBluetoothPlan', 'not_verified') if requested == 'usb' else 'not_applicable',
                'startFlags': start_flags}
    if state.get('inputAccess') is not True or ('--mute-monitors' in flags or '--no-mute-monitors' not in flags and state.get('preferredMuteMonitors')) and state.get('accessibilityAccess') is not True:
        return {'ok': False, 'state': 'permission_required', 'message': 'Allow the required relay permission before selecting Headset'}
    connected = False
    if needs_connection:
        try:
            connected = backend.connect_headset(previous)
            metadata = backend.relay('verify', ['--wait-for-devices', *verify_flags])
            if connected:
                backend.preserve_connection_routes(previous)
        except Exception as error:
            return {'ok':False, 'state':'unavailable', 'message':str(error)}
    if metadata.get('state') != 'verified_metadata':
        return {'ok':False, 'state':'unavailable', 'message':metadata.get('message','EPOS audio endpoint is unavailable')}
    if state.get('running'):
        # Let native Start preserve its own idempotence/conflicting-mode contract.
        if not metadata.get('sourceDefault'):
            return {'ok': False, 'state': 'busy', 'message': 'The running relay has a different output route; no route was changed'}
        return backend.relay('start', start_flags)
    changed = False
    owned_uid = ''
    try:
        # A concurrent user choice wins; never silently replace a newer snapshot.
        if connected:
            backend.preserve_connection_routes(previous)
        if not snapshot and any(backend.current(kind)['uid'] != previous[kind]['uid'] and not (connected and kind == 'output' and backend.current(kind)['uid'].lower() == HEADSET_OUTPUT_UID) for kind in previous):
            raise PreparationError('Audio selection changed before Headset preparation')
        if not metadata.get('sourceDefault'):
            owned_uid = backend.source_output()['uid']
            changed = owned_uid != previous['output']['uid']
            switched = backend.switch()
            if switched.get('status') != 'ok' or not switched.get('output_verified'):
                raise PreparationError('Scarlett output selection or microphone preservation was not verified')
        if not changed:
            owned_uid = previous['output']['uid']
        # On an already selected Scarlett there is no intervening write.
        # Compare all three routes again immediately before the single Start.
        verified = backend.relay('verify', verify_flags)
        if verified.get('ok') is not True:
            raise PreparationError('Scarlett Loopback preparation was not verified')
        fresh = current_routes(verified)
        if snapshot and (fresh['output'] if fresh else backend.current('output'))['uid'] != previous['output']['uid']:
            raise PreparationError('Audio selection changed before Headset preparation')
        if any((fresh[kind] if fresh else backend.current(kind))['uid'] != previous[kind]['uid'] for kind in ('input', 'system')):
            raise PreparationError('Microphone or alert output changed during Headset preparation')
        try:
            receipt = backend.relay('start', start_flags)
        except PreparationError:
            # Lost Start acknowledgement is not permission to repeat Start or to
            # undo the route of a possibly active relay. Resolve with one readback.
            receipt = backend.relay('status')
        if receipt.get('_exitCode', 0) == 0 and receipt.get('ok') and receipt.get('state') == 'running' and receipt.get('running'):
            after = backend.relay('verify', verify_flags)
            final = current_routes(after)
            preserved = all((final[kind] if final else backend.current(kind))['uid'] == previous[kind]['uid'] for kind in ('input', 'system'))
            prepared = after.get('ok') is True
            if prepared and snapshot:
                output = final['output'] if final else backend.current('output')
                prepared = output['uid'] == previous['output']['uid']
            return {**receipt, 'ok': bool(preserved and prepared), 'state': 'running' if preserved and prepared else 'unknown', 'connectedHeadset':connected, 'preparedSource': changed,
                    'inputPreserved': preserved, 'alertsPreserved': preserved, 'outputPrepared': prepared}
        current = backend.relay('status')
        if current.get('running') is False and current.get('busy') is False and not current.get('ownsMonitorMute'):
            restore = backend.restore_output(previous['output'], owned_uid) if changed else 'unchanged'
            return failure_receipt({**receipt, 'preparedSource': changed}, restore)
        return {**receipt, 'ok': False, 'state': 'unknown', 'message': 'Start was not confirmed; check relay status before changing its route', 'preparedSource': changed}
    except Exception as error:
        # Inspect first and preserve possible active I/O. Recovery may retain a
        # newer user output or leave Scarlett selected, but never blindly writes.
        restore = 'unchanged'
        if changed:
            try:
                current = backend.relay('status')
                if current.get('running') is False and current.get('busy') is False and not current.get('ownsMonitorMute'):
                    restore = backend.restore_output(previous['output'], owned_uid)
                else:
                    restore = 'held_for_unconfirmed_relay'
            except Exception:
                restore = 'unconfirmed'
        return failure_receipt({'state': 'error', 'message': str(error)}, restore)


class CommandParser(argparse.ArgumentParser):
    def error(self, message: str) -> None:
        self.print_usage(sys.stderr)
        self.exit(64, f'{self.prog}: {message}\n')

def main() -> int:
    global HEADSET_ADDRESS, HEADSET_OUTPUT_UID, HEADSET_INPUT_UID
    parser = CommandParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('--prepare-source', action='store_true', required=True)
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('--destination', choices=['usb', 'bluetooth'])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--mute-monitors', action='store_true')
    mode.add_argument('--no-mute-monitors', action='store_true')
    args = parser.parse_args()
    flags = ['--mute-monitors'] if args.mute_monitors else ['--no-mute-monitors'] if args.no_mute_monitors else []
    try:
        profile = args.root / 'Scarlett to Headset Relay.app/Contents/Resources/Devices.json'
        HEADSET_OUTPUT_UID = json.loads(profile.read_text())['bluetooth'].lower()
        HEADSET_ADDRESS = HEADSET_OUTPUT_UID.split(':')[0]
        HEADSET_INPUT_UID = HEADSET_ADDRESS + ':input'
        lock_path = Path(tempfile.gettempdir()) / f'codex-audio-output-{os.getuid()}.lock'
        descriptor = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        with os.fdopen(descriptor, 'w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = prepare_and_start(Backend(args.root), flags, args.dry_run, args.destination)
    except Exception as error:
        result = {'ok': False, 'state': 'error', 'message': str(error)}
    result.pop('_exitCode', None)
    print(json.dumps(result))
    return 0 if result.get('ok') else 1

if __name__ == '__main__':
    sys.exit(main())
