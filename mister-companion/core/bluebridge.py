import json
import os
import time
from pathlib import Path
import requests
import subprocess
import serial
from serial.tools import list_ports
import psutil
from core.bluebridge_protocol import BlueBridgeManager, _uf2_info, _inspect_bluebridge_firmware
from core.bluebridge_releases import version_key, bluebridge_release, download_bluebridge_release
from core.remote_daemon import REMOTE_DAEMON_PORT
from core.bluebridge_models import bluebridge_identity, bluebridge_feature, is_bluebridge_lite
from core.bluebridge_devices import read_boot_target, write_boot_firmware, boot_target_matches_adapter, connected_usb_identity


def supports_dualsense(firmware):
    try:
        return version_key(firmware) >= version_key('1.1.0')
    except ValueError:
        return False


PS3_OUTPUT_MODE = 8


def supports_ps3_output(data):
    if not bluebridge_feature(data, 'output_selection'):
        return False
    try:
        return version_key(data.get('firmware')) >= version_key('2.3.0')
    except ValueError:
        return False


OUTPUT_NAMES = {
    1: 'MiSTer', 2: 'X-Input (BlueBridge)', 3: 'Generic HID',
    4: 'Nintendo Switch', 5: 'Xbox 360', 6: 'DualSense',
    7: 'X-Input (X360)', PS3_OUTPUT_MODE: 'PS3 (DualShock 3)',
}
USB_MANAGEMENT_WARNING = (
    'On some devices, this mode may lose the USB serial connection, so BlueBridge '
    'management will be unavailable. Hold BOOTSEL for 5 seconds to disconnect all '
    'controllers and return to MiSTer mode. Saved output overrides are preserved '
    'and apply again when the controller reconnects. Continue?'
)

PS3_MANAGEMENT_WARNING = (
    'PS3 (DualShock 3) output disables USB management and uses a single controller. Configure and pair the '
    'adapter before switching. Hold BOOTSEL for 5 seconds to disconnect all '
    'controllers and return to MiSTer mode. Saved output overrides are preserved '
    'and apply again when the controller reconnects. Continue?'
)


def validate_output_mode(manager, mode):
    if type(mode) is not int or mode not in OUTPUT_NAMES:
        raise ValueError('Invalid output mode')
    hello = manager.request_json('HELLO')
    if is_bluebridge_lite(hello) and mode != 1:
        raise ValueError('BlueBridge Lite supports MiSTer output only')
    if mode == 7 and not hello.get('capabilities', {}).get('native_xinput_modes'):
        raise ValueError('X-Input (X360) requires BlueBridge firmware v2.0.0 or later.')
    if mode == 6 and not supports_dualsense(hello.get('firmware')):
        raise ValueError('DualSense requires BlueBridge firmware v1.1.0 or later.')
    if mode == PS3_OUTPUT_MODE and not supports_ps3_output(hello):
        raise ValueError('PS3 (DualShock 3) requires BlueBridge Full firmware v2.3.0 or later.')
    return mode


def save_controller_output(manager, payload):
    if not isinstance(payload, dict):
        raise ValueError('Invalid controller output settings')
    for key, maximum in (('index', 7), ('id', 4294967295), ('mode', PS3_OUTPUT_MODE)):
        value = payload.get(key)
        if type(value) is not int or not 0 <= value <= maximum:
            raise ValueError('Invalid controller output ' + key)
    if not manager.request_json('HELLO').get('capabilities', {}).get('controller_output_override'):
        raise ValueError('Controller output overrides require BlueBridge firmware v2.0.0 or later.')
    if payload['mode']:
        validate_output_mode(manager, payload['mode'])
    return manager.request_json('CONTROLLER_OUTPUT_SET', payload['index'], payload['id'], payload['mode'])


def save_controller_model(manager, payload):
    if not isinstance(payload, dict):
        raise ValueError('Invalid controller model settings')
    for key, maximum in (('index', 7), ('id', 4294967295), ('model', 1)):
        value = payload.get(key)
        if type(value) is not int or not 0 <= value <= maximum:
            raise ValueError('Invalid controller model ' + key)
    if not bluebridge_feature(manager.request_json('HELLO'), 'controller_model_override'):
        raise ValueError('Controller model selection requires BlueBridge firmware v2.1.1 or later.')
    current = manager.request_json('CONTROLLER_MODEL_GET', payload['index'])
    if current.get('id') != payload['id']:
        raise ValueError('The selected controller changed. Refresh controllers and try again.')
    if payload['model'] and current.get('model_override_available') is not True:
        raise ValueError('Controller model selection is available only for generic X-Input or D-Input devices.')
    return manager.request_json('CONTROLLER_MODEL_SET', payload['index'], payload['id'], payload['model'])


def _manager_release(manager, force=False):
    status = manager.status()
    if not status.get('detected'):
        raise RuntimeError('Connect a BlueBridge adapter before downloading firmware')
    return bluebridge_release(status.get('firmware', ''), force=force, edition=bluebridge_identity(status)['edition'])


def _windows_removable_volumes():
    from ctypes import windll

    kernel = windll.kernel32
    drives = kernel.GetLogicalDrives()
    for index, letter in enumerate('ABCDEFGHIJKLMNOPQRSTUVWXYZ'):
        if drives & (1 << index):
            root = letter + ':\\'
            if kernel.GetDriveTypeW(root) == 2:  # DRIVE_REMOVABLE
                yield Path(root)


def boot_volumes():
    roots = set()
    try:
        partitions = psutil.disk_partitions(all=True)
    except OSError:
        if os.name != 'nt':
            raise
        partitions = []
    for part in partitions:
        filesystem = (part.fstype or '').lower()
        options = set((part.opts or '').lower().split(','))
        if filesystem in ('nfs', 'nfs4', 'cifs', 'smbfs', 'smb', 'sshfs', 'fuse.sshfs', 'autofs') or 'remote' in options or part.mountpoint.startswith(('\\\\', '//')):
            continue
        roots.add(Path(part.mountpoint))
    if os.name == 'nt':
        roots.update(_windows_removable_volumes())

    found = []
    for path in roots:
        try:
            if (path / 'INFO_UF2.TXT').is_file():
                found.append(read_boot_target(str(path)))
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
            pass
    return sorted(found, key=lambda item: item["path"])


def flash_volume(data, volume, progress=None):
    if not isinstance(volume, dict):
        raise ValueError('Select a verified BOOTSEL device before flashing')
    return write_boot_firmware(data, volume, _uf2_info(data), progress)


class USBAdapter(BlueBridgeManager):
    def __init__(self, port, info):
        super().__init__(info.get('serial') or port)
        self.path = port
        self.info = info
        self.connection = None
        self.staged = None

    def connect(self):
        if self.connection and self.connection.is_open:
            return
        ports = [p for p in list_ports.comports() if (p.serial_number or p.device) == self.adapter_id]
        if not ports:
            raise RuntimeError('Selected MC BlueBridge adapter is disconnected')
        self.path = ports[0].device
        self.connection = serial.Serial(self.path, 115200, timeout=0.15, write_timeout=3)
        self.rx = b''
        try:
            hello = self.request_json('HELLO')
            if not bluebridge_identity(hello):
                raise RuntimeError('This device is not MC BlueBridge')
            if hello.get('adapter_id') and hello['adapter_id'] != self.adapter_id:
                raise RuntimeError('Adapter identity changed')
            self.hello = hello
            self.adapter_name = hello.get('adapter_name') or 'MC BlueBridge adapter'
            self.verified = True
        except Exception:
            self.close()
            raise

    def close(self):
        if self.connection:
            self.connection.close()
        self.connection = None

    def _write(self, data):
        self.connection.write(data.encode('utf-8'))

    def _readline(self, timeout):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            pos = self.rx.find(b'\n')
            if pos >= 0:
                result, self.rx = self.rx[:pos], self.rx[pos + 1:]
                return result.decode('utf-8').rstrip('\r')
            self.rx += self.connection.read(max(1, self.connection.in_waiting))
        raise TimeoutError('BlueBridge did not respond')

    def reset_configuration(self):
        self.request('FORGET_ALL', timeout=4)
        try:
            self.request('CONFIG_RESET', timeout=2)
        except (OSError, TimeoutError):
            pass
        self.close()
        end = time.monotonic() + 30
        while time.monotonic() < end:
            status = self.status()
            if status.get('detected'):
                self.request('PAIR_STOP')
                if self.controllers().get('controllers'):
                    raise RuntimeError('Configuration reset could not be verified')
                return
            time.sleep(0.3)
        raise RuntimeError('Configuration reset was requested, but adapter did not return')

    def install(self, configuration, progress=None):
        report = progress or (lambda percent, message: None)
        if configuration not in ('preserve', 'reset') or not self.staged:
            raise ValueError('Select and validate firmware first')
        data = self.staged
        info = _inspect_bluebridge_firmware(data, self)
        if configuration == 'preserve':
            backup = self.export_config()
            folder = Path.home() / 'MiSTer-Companion' / 'BlueBridge-Backups'
            folder.mkdir(parents=True, exist_ok=True)
            (folder / (str(self.adapter_id).replace('/', '_').replace('\\', '_').replace(':', '_') + '-pre-update.bbconfig')).write_text(json.dumps(backup, indent=2))
        # Query physical USB metadata only when an update actually needs it.
        # In particular, CIM/PnP queries must not block normal Windows discovery.
        adapter_usb = connected_usb_identity(self.path, self.info.get('serial', ''))
        if not adapter_usb.get('usb_serial'):
            raise RuntimeError('Cannot verify the adapter USB identity; use Install / Recover with an explicitly selected device')
        previous = {v['fingerprint'] for v in boot_volumes()}
        report(-1, 'Restarting adapter into BOOTSEL…')
        reboot_error = None
        try:
            self.request('REBOOT_BOOTSEL')
        except (OSError, TimeoutError) as exc:
            reboot_error = exc
        finally:
            self.close()
        end = time.monotonic() + 20
        volumes = []
        while time.monotonic() < end:
            volumes = [v for v in boot_volumes() if v['fingerprint'] not in previous and boot_target_matches_adapter(v, adapter_usb, info)]
            if len(volumes) > 1:
                raise RuntimeError('Multiple BOOTSEL devices match the adapter; firmware was not written')
            if volumes:
                break
            time.sleep(0.25)
        if len(volumes) != 1:
            raise RuntimeError('Unable to verify the selected adapter in BOOTSEL mode. Firmware was not written. Use Install / Recover and explicitly select its BOOTSEL device.') from reboot_error
        flash_volume(data, volumes[0], report)
        report(-1, 'Firmware copied. Waiting for the adapter to restart…')
        end = time.monotonic() + 60
        status = {}
        while time.monotonic() < end:
            status = self.status()
            if status.get('detected'):
                break
            time.sleep(0.5)
        if not status.get('detected'):
            raise RuntimeError('Firmware transferred, but BlueBridge did not return. Reconnect the adapter to verify.')
        if bluebridge_identity(status)['edition'] != info['edition'] or version_key(status.get('firmware', '0.0.0')) != version_key(info['version']):
            raise RuntimeError('Firmware transferred, but installed version could not be verified')
        if configuration == 'reset':
            self.reset_configuration()
        self.staged = None
        report(100, 'Firmware version verified. Update complete.')
        return {'firmware': {**info, 'state': 'success', 'message': 'Firmware updated successfully'}}


class BlueBridgeService:
    def __init__(self, host=''):
        self.host = host
        self.adapter_id = ''
        self.managers = {}
        self.diagnostic_managers = {}

    def close(self):
        for manager in set(self.managers.values()) | set(self.diagnostic_managers.values()):
            manager.diagnostics.finish()
            manager.close()

    def adapters(self):
        if self.host:
            return self.api('adapters')['adapters']
        result = []
        present = set()
        for port in list_ports.comports():
            if not ((port.vid == 0x2e8a and (port.pid in (0x10b1, 0x10b2, 0x10b3, 0x10c6) or 0xb000 <= (port.pid or 0) <= 0xbfff)) or (port.vid, port.pid) in ((0x0f0d, 0x0092), (0x054c, 0x0ce6), (0x045e, 0x028e))):
                continue
            key = port.serial_number or port.device
            present.add(key)
            manager = self.managers.get(key)
            if manager is None:
                manager = USBAdapter(port.device, {'serial': port.serial_number or '', 'product': port.product or ''})
                if key in self.diagnostic_managers:
                    manager.diagnostics = self.diagnostic_managers[key].diagnostics
                    self.diagnostic_managers[key] = manager
                self.managers[key] = manager
            try:
                manager.connect()
                result.append(dict(bluebridge_identity(manager.hello), id=key, name=manager.adapter_name, port=port.device))
            except Exception:
                manager.close()
        for key in set(self.managers) - present:
            manager = self.managers.pop(key)
            manager.diagnostics.finish()
            manager.close()
        return result

    def api(self, path, payload=None, data=None, progress=None):
        route, _, query = path.partition('?')
        if self.host:
            response = requests.request('POST' if payload is not None or data is not None else 'GET', f'http://{self.host}:{REMOTE_DAEMON_PORT}/api/bluebridge/{path}', headers={'X-BlueBridge-Adapter': self.adapter_id, 'Content-Type': 'application/octet-stream' if data is not None else 'application/json'}, json=payload if data is None else None, data=data, timeout=150 if route.startswith('firmware/') else 20)
            if route in ('touch-mouse', 'ds4-mouse', 'lightbar/palette', 'lightbar/controller', 'controllers/output', 'controllers/model', 'output') and response.status_code == 400:
                raise RuntimeError(response.json().get('message') or 'BlueBridge settings could not be saved')
            response.raise_for_status()
            result = response.json()
            if route == 'status' and isinstance(result.get('status'), dict):
                try:
                    daemon_version = version_key(result.get('version', '0.0.0'))
                    minimum = '4.6.0' if is_bluebridge_lite(result['status']) else '4.5.0'
                    result['status']['safe_firmware_updates'] = daemon_version >= version_key(minimum)
                    result['status']['controller_model_management'] = daemon_version >= version_key('4.6.0')
                    result['status']['ps3_output_management'] = daemon_version >= version_key('4.7.0')
                except ValueError:
                    result['status']['safe_firmware_updates'] = False
                    result['status']['controller_model_management'] = False
                    result['status']['ps3_output_management'] = False
            if result.get('ok') is False:
                raise RuntimeError(result.get('message', 'BlueBridge request failed'))
            return result
        manager = self.managers.get(self.adapter_id)
        if route.startswith('diagnostics'):
            manager = manager or self.diagnostic_managers.get(self.adapter_id)
        if not manager:
            raise RuntimeError('Select a connected MC BlueBridge adapter')
        p = payload or {}
        with manager.lock:
            if route in ('profile/tuning', 'profile/macro', 'mode', 'controllers/output') and payload is not None:
                feature = {'profile/tuning':'profile_tuning', 'profile/macro':'macros', 'mode':'multi_controller_mode', 'controllers/output':'controller_output_override'}[route]
                if not bluebridge_feature(manager.request_json('HELLO'), feature):
                    raise ValueError('This feature is not available on the connected BlueBridge adapter')
            if route == 'profile/map' and is_bluebridge_lite(manager.hello) and int(p.get('output', -1)) in range(16, 22):
                raise ValueError('BlueBridge Lite supports button remapping only')
            if route.startswith('diagnostics'):
                if route == 'diagnostics/start':
                    manager.diagnostics.start(manager)
                    self.diagnostic_managers[self.adapter_id] = manager
                elif route == 'diagnostics/stop': manager.diagnostics.finish()
                elif route == 'diagnostics/report': return {'report': manager.diagnostic_report()}
                elif route != 'diagnostics': raise ValueError('Unknown diagnostic action')
                return {'diagnostics': manager.diagnostics.summary()}
            if route == 'status': return {'status': manager.status()}
            if route == 'mode':
                if payload is None: return {'mode': manager.request_json('MODE_GET')}
                enabled = p.get('multi_controller')
                if not isinstance(enabled, bool): raise ValueError('Invalid controller mode')
                if not manager.status().get('capabilities', {}).get('multi_controller_mode'):
                    raise RuntimeError('Controller mode requires newer BlueBridge firmware')
                manager.request('MODE_SET', int(enabled))
                manager.close()
                self.managers.pop(self.adapter_id, None)
                deadline = time.monotonic() + 15
                while time.monotonic() < deadline:
                    time.sleep(0.5)
                    self.adapters()
                    replacement = self.managers.get(self.adapter_id)
                    if replacement:
                        try:
                            mode = replacement.request_json('MODE_GET')
                            if mode.get('multi_controller') == enabled: return {'ok': True, 'mode': mode}
                        except Exception:
                            pass
                raise RuntimeError('Adapter restarted. Refresh adapters to reconnect.')
            if route in ('touch-mouse', 'ds4-mouse', 'lightbar/palette', 'lightbar/controller'):
                return self.save_ds4_settings(manager, route, p)
            if route == 'controllers/model':
                if payload is None: raise ValueError('Controller model settings require POST')
                return {'settings': save_controller_model(manager, p)}
            if route == 'controllers/output':
                if payload is None: raise ValueError('Controller output settings require POST')
                return {'settings': save_controller_output(manager, p)}
            if route == 'controllers': return {'controllers': manager.controllers()}
            if route == 'blocked-devices': return {'blocked_devices': manager.blocked_devices()}
            if route == 'profiles': return {'profiles': manager.profiles()}
            if route == 'profile': return {'profile': manager.profile(int(query.split('=')[-1]))}
            if route == 'capture/status': return {'capture': manager.request_json('CAPTURE_STATUS')}
            if route == 'config/export': return manager.export_config()
            if route == 'config/import': manager.import_config(p); return {'ok': True}
            if route == 'firmware/releases': return {'release': _manager_release(manager, force='force=1' in query)}
            if route in ('firmware/inspect', 'firmware/download'):
                manager.staged = None
                if route.endswith('download'):
                    release = _manager_release(manager)
                    data = download_bluebridge_release(release)
                if not data or len(data) > 8 * 1024 * 1024: raise ValueError('Invalid firmware size')
                info = _inspect_bluebridge_firmware(data, manager)
                if route.endswith('download') and version_key(info['version']) != version_key(release['version']): raise ValueError('Firmware does not match release tag')
                manager.staged = data
                return {'firmware': info}
            if route == 'firmware/install': return manager.install(p.get('configuration', 'preserve'), progress)
            if route == 'firmware/cancel': manager.staged = None; return {'ok': True}
            if route == 'profile/tuning':
                manager.request('PROFILE_TUNE', p['profile'], *[int(bool(p.get(k))) for k in ('invert_x','invert_y','invert_rx','invert_ry')], *[int(p[k]) for k in ('deadzone_left','deadzone_right','trigger_deadzone','turbo_rate_hz','turbo_mask')])
                if not manager.status().get('multi_controller') and bluebridge_feature(manager.hello, 'turbo'):
                    manager.request('PROFILE_TURBO_MODIFIER', p['profile'], p['turbo_modifier'])
                    manager.request('PROFILE_TURBO_CONTROL', p['profile'], int(p['turbo_enabled']), p['turbo_control_mode'], p['turbo_control_button'])
                return {'ok': True}
            commands = {
                'adapter/rename': ('ADAPTER_RENAME', [p.get('name', '')]),
                'controllers/rename': ('CONTROLLER_RENAME', [p.get('index', -1), p.get('name', '')]),
                'controllers/select': ('CONTROLLER_SELECT', [p.get('index', -1)]),
                'controllers/forget': ('CONTROLLER_FORGET', [p.get('index', -1)]),
                'controllers/disconnect': ('CONTROLLER_DISCONNECT', []),
                'blocked-devices/block': ('DEVICE_BLOCK', [p.get('id', ''), p.get('name', 'Bluetooth Device')]),
                'blocked-devices/unblock': ('DEVICE_UNBLOCK', [p.get('id', '')]),
                'pair': ('PAIR_START' if p.get('start', True) else 'PAIR_STOP', []),
                'forget': ('FORGET_ALL', []),
                'capture/start': ('CAPTURE_START', [p.get('mode', 'ONCE')]),
                'capture/stop': ('CAPTURE_STOP', []),
                'rumble': ('CONTROLLER_RUMBLE', [p.get('strength', 128), p.get('duration', 500)]),
                'profiles/create': ('PROFILE_CREATE', [p.get('name', '')]),
                'profiles/duplicate': ('PROFILE_DUPLICATE', [p.get('index', -1), p.get('name', '')]),
                'profiles/rename': ('PROFILE_RENAME', [p.get('index', -1), p.get('name', '')]),
                'profiles/select': ('PROFILE_SELECT', [p.get('index', -1)]),
                'profiles/delete': ('PROFILE_DELETE', [p.get('index', -1)]),
                'profile/map': ('PROFILE_MAP', [p.get('profile', -1), p.get('input', -1), p.get('output', -1)]),
                'profile/macro': ('PROFILE_MACRO', [p.get('profile', -1), p.get('macro', -1), int(p.get('enabled', False)), p.get('name', ''), p.get('output_mask', 0)]),
                'profile/mister-mapping': ('PROFILE_MAPPING_SHARE' if p.get('mode') == 'share' else 'PROFILE_MAPPING_SEPARATE', [p.get('profile', -1)] + ([p.get('target', -1)] if p.get('mode') == 'share' else [])),
            }
            if route == 'output':
                if payload is not None:
                    mode = validate_output_mode(manager, p.get('mode'))
                    manager.request('OUTPUT_SET', mode)
                    manager.close()
                    return {'output': {'mode': mode, 'name': OUTPUT_NAMES[mode]}}
                return {'output': manager.request_json('OUTPUT_GET')}
            if route == 'config/reset':
                manager.reset_configuration(); return {'ok': True}
            if route not in commands: raise ValueError('Unknown BlueBridge operation')
            command, args = commands[route]
            if any('|' in str(a) or '\n' in str(a) or '\r' in str(a) for a in args): raise ValueError('Invalid command value')
            manager.request(command, *args)
            if route in ('adapter/rename','profiles/select','profile/mister-mapping'): manager.close()
            return {'ok': True}


    def save_ds4_settings(self, manager, route, settings):
        capabilities = manager.request_json('HELLO').get('capabilities', {})
        if route == 'ds4-mouse':
            if not capabilities.get('ds4_right_click'):
                raise RuntimeError('This firmware does not support the right-click option')
            if type(settings.get('right_click')) is not bool:
                raise ValueError('right_click must be a boolean')
            manager.request('DS4_MOUSE_SET', int(settings['right_click']))
            return {'settings': manager.request_json('DS4_MOUSE_GET')}
        if route == 'touch-mouse':
            if not capabilities.get('touch_mouse'):
                raise RuntimeError('This firmware does not support touchpad mouse output')
            enabled = int(settings['enabled'])
            aim = settings.get('ds4_aim')
            if aim is None:
                result = manager.request_json('TOUCH_MOUSE_SET', enabled)
            else:
                if not capabilities.get('ds4_gyro'):
                    raise RuntimeError('This firmware does not support DS4 gyro aiming')
                result = manager.request_json(
                    'DS4_AIM_SET', int(aim['enabled']), aim['sensitivity'],
                    aim['activation'], aim['flags'], aim['pause_button'], enabled,
                )
            if result.get('restart_required'):
                manager.close()
            return {'mouse': result}

        if not capabilities.get('ds4_lightbar'):
            raise RuntimeError('This firmware does not support DS4 light bar settings')
        if route == 'lightbar/palette':
            channels = [channel for rgb in settings['players'] for channel in rgb]
            manager.request('LIGHTBAR_PALETTE_SET', settings['theme'], *channels)
        else:
            manager.request(
                'LIGHTBAR_SET', settings['index'], settings['id'], settings['player'],
                int(settings['custom_enabled']), *settings['rgb'],
            )
        return {'ok': True}
