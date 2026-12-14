"""Read-only USB identity and fail-closed BOOTSEL target verification."""
import hashlib
import json
import os
import platform
import plistlib
import re
import subprocess
from pathlib import Path


def _read_device_text(path):
    try:
        return Path(path).read_text(errors='replace').strip()
    except OSError:
        return ''


def normalized_usb_serial(value):
    return re.sub(r'[^A-Z0-9]', '', str(value).upper())


def linux_usb_identity(node):
    path = Path(node).resolve()
    for parent in (path,) + tuple(path.parents):
        if (parent / 'idVendor').is_file():
            return {'usb_path': str(parent), 'usb_serial': _read_device_text(parent / 'serial'),
                    'usb_vid': int(_read_device_text(parent / 'idVendor'), 16),
                    'usb_pid': int(_read_device_text(parent / 'idProduct'), 16)}
    return {}


def _windows_usb_identity(volume='', port=''):
    # Walk from either a disk or a COM interface to its physical USB device.
    script = r'''
$ErrorActionPreference = 'Stop'
$volume = __VOLUME__
$port = __PORT__
if ($volume) {
  $logical = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $volume + "'")
  $partitions = @(Get-CimAssociatedInstance -InputObject $logical -Association Win32_LogicalDiskToPartition)
  if ($partitions.Count -ne 1) { throw 'Ambiguous partition' }
  $disks = @(Get-CimAssociatedInstance -InputObject $partitions[0] -Association Win32_DiskDriveToDiskPartition)
  if ($disks.Count -ne 1) { throw 'Ambiguous disk' }
  $id = $disks[0].PNPDeviceID
} else {
  $ports = @(Get-CimInstance Win32_SerialPort | Where-Object { $_.DeviceID -eq $port })
  if ($ports.Count -ne 1) { throw 'Unable to identify serial interface' }
  $id = $ports[0].PNPDeviceID
}
for ($i=0; $i -lt 12 -and $id; $i++) {
  $usb = [regex]::Match($id, '^USB\\VID_([0-9A-F]{4})&PID_([0-9A-F]{4})\\', 'IgnoreCase')
  if ($usb.Success -and $id -notmatch '&MI_') {
    $locations = @(Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_LocationPaths' -ErrorAction SilentlyContinue)
    $location = if ($locations) { @($locations[0].Data)[0] } else { '' }
    @{ usb_path=$location; usb_serial=($id -split '\\')[-1]; usb_vid=[Convert]::ToInt32($usb.Groups[1].Value,16); usb_pid=[Convert]::ToInt32($usb.Groups[2].Value,16) } | ConvertTo-Json -Compress
    exit
  }
  $id = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent').Data
}
throw 'Physical USB device not found'
'''
    script = script.replace('__VOLUME__', "'" + volume.replace("'", "''") + "'").replace('__PORT__', "'" + port.replace("'", "''") + "'")
    result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', script], capture_output=True, text=True, timeout=12, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    if result.returncode:
        return {}
    value = json.loads(result.stdout)
    return value if isinstance(value, dict) else {}


def _mac_usb_identity(volume='', port=''):
    disk = ''
    if volume:
        info = plistlib.loads(subprocess.check_output(['diskutil', 'info', '-plist', volume], timeout=8))
        disk = info.get('ParentWholeDisk') or info.get('DeviceIdentifier', '')
    tree = plistlib.loads(subprocess.check_output(['ioreg', '-a', '-r', '-c', 'IOUSBHostDevice'], timeout=8))
    matches = []
    def walk(node, usb=None):
        if not isinstance(node, dict):
            return
        if node.get('USB Serial Number') or (node.get('idVendor') is not None and node.get('idProduct') is not None):
            usb = {'usb_serial': str(node.get('USB Serial Number', '')), 'usb_path': str(node.get('locationID', '')),
                   'usb_vid': node.get('idVendor'), 'usb_pid': node.get('idProduct')}
        if usb and ((port and port in (node.get('IOCalloutDevice'), node.get('IODialinDevice'))) or (disk and node.get('BSD Name') in (disk, disk + 's1'))):
            matches.append(usb)
        for child in node.get('IORegistryEntryChildren', []):
            walk(child, usb)
    for node in tree:
        walk(node)
    unique = {json.dumps(value, sort_keys=True): value for value in matches}
    return next(iter(unique.values())) if len(unique) == 1 else {}


def connected_usb_identity(port, serial=''):
    system = platform.system()
    try:
        if system == 'Linux':
            value = linux_usb_identity('/sys/class/tty/' + os.path.basename(port) + '/device')
        elif system == 'Windows':
            value = _windows_usb_identity(port=port)
        elif system == 'Darwin':
            value = _mac_usb_identity(port=port)
        else:
            value = {}
    except (OSError, ValueError, subprocess.SubprocessError):
        value = {}
    if serial and not value.get('usb_serial'):
        value['usb_serial'] = serial
    return value


def boot_family(text):
    families = {value.upper() for value in re.findall(r'\b(RP2040|RP2350)\b', text, re.I)}
    # The original RP2040 ROM uses RP2, not the literal chip name RP2040.
    if re.search(r'^Board-ID:\s*RPI-RP2\s*$', text, re.I | re.M) or re.search(r'^Model:\s*Raspberry Pi RP2\s*$', text, re.I | re.M):
        families.add('RP2040')
    if len(families) != 1:
        raise ValueError('Selected volume is not an unambiguous supported Pico BOOTSEL device')
    return families.pop()


def read_boot_target(volume):
    path = Path(volume)
    before = path.stat()
    text = (path / 'INFO_UF2.TXT').read_text(errors='replace')
    family = boot_family(text)
    system = platform.system()
    if system == 'Linux':
        identity = linux_usb_identity('/sys/dev/block/%d:%d' % (os.major(before.st_dev), os.minor(before.st_dev)))
    elif system == 'Windows':
        identity = _windows_usb_identity(volume=str(path)[:2])
    elif system == 'Darwin':
        identity = _mac_usb_identity(volume=str(path))
    else:
        identity = {}
    after = path.stat()
    if (before.st_dev, before.st_ino) != (after.st_dev, after.st_ino):
        raise RuntimeError('BOOTSEL volume changed while checking its identity')
    raw_serial = str(identity.get('usb_serial', ''))
    serial = normalized_usb_serial(raw_serial)
    # RP2040 BOOTSEL uses a ROM-build serial, not the flash ID used by firmware.
    # Require physical USB topology for that family; never trust a drive label alone.
    if family == 'RP2040':
        usb_ids = (identity.get('usb_vid'), identity.get('usb_pid'))
        verified = bool(identity.get('usb_path')) and usb_ids in ((0x2e8a, 0x0003), (None, None))
    else:
        verified = len(serial) >= 8 and len(set(serial)) > 1 and not (system == 'Windows' and '&' in raw_serial)
    model = 'Pico W (Lite)' if family == 'RP2040' else 'Pico 2 W (Full)'
    token = {'family': family, 'usb_serial': serial, 'usb_path': identity.get('usb_path', ''), 'usb_vid': identity.get('usb_vid'), 'usb_pid': identity.get('usb_pid'), 'info': text, 'volume_device': before.st_dev, 'volume_inode': before.st_ino}
    fingerprint = hashlib.sha256(json.dumps(token, sort_keys=True).encode()).hexdigest()
    return dict(identity, path=str(path), family=family, edition='lite' if family == 'RP2040' else 'full', usb_serial=serial, verified=verified, fingerprint=fingerprint, volume_device=before.st_dev, volume_inode=before.st_ino, label='%s — %s — USB %s' % (path, family, serial or identity.get('usb_path') or 'identity unavailable'), model=model)


def same_boot_target(expected, current):
    return bool(expected and current and expected.get('verified') and current.get('verified') and expected.get('fingerprint') == current.get('fingerprint'))


def boot_target_matches_adapter(target, adapter, firmware):
    if not target.get('verified') or target.get('family') != firmware.get('family'):
        return False
    old_path, new_path = adapter.get('usb_path'), target.get('usb_path')
    if target['family'] == 'RP2040':
        # Serial changes across firmware/ROM modes and is shared by RP2040 units.
        return bool(old_path and new_path and old_path == new_path)
    serial = normalized_usb_serial(adapter.get('usb_serial', ''))
    if not serial or serial != target.get('usb_serial'):
        return False
    return not old_path or not new_path or old_path == new_path


def write_boot_firmware(data, expected, firmware, progress=None):
    """Never choose a target here: only write a previously selected fingerprint."""
    if not expected or not expected.get('verified'):
        raise RuntimeError('Unable to verify the selected BOOTSEL device identity; firmware was not written')
    current = read_boot_target(expected['path'])
    if not same_boot_target(expected, current):
        raise RuntimeError('The selected BOOTSEL device changed; select it again. Firmware was not written')
    if current['family'] != firmware['family']:
        raise ValueError('Selected %s device cannot accept %s firmware' % (current['family'], firmware['label']))
    report = progress or (lambda percent, message: None)
    directory_fd = None
    target = None
    written = 0
    try:
        if os.name == 'posix':
            directory_fd = os.open(current['path'], os.O_RDONLY | getattr(os, 'O_DIRECTORY', 0))
            stat = os.fstat(directory_fd)
            if (stat.st_dev, stat.st_ino) != (current['volume_device'], current['volume_inode']):
                raise RuntimeError('BOOTSEL volume was replaced; firmware was not written')
            fd = os.open(firmware['asset'], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o666, dir_fd=directory_fd)
            target = os.fdopen(fd, 'wb', buffering=0)
        else:
            target = open(Path(current['path']) / firmware['asset'], 'wb', buffering=0)
        if not same_boot_target(expected, read_boot_target(expected['path'])):
            raise RuntimeError('BOOTSEL device changed before writing; firmware was not written')
        while written < len(data):
            count = target.write(memoryview(data)[written:written + 65536])
            if not count:
                raise OSError('Firmware copy stopped before all bytes were written')
            written += count
            report(int(written * 100 / len(data)), 'Writing %s firmware to selected BOOTSEL device…' % firmware['label'])
        try:
            os.fsync(target.fileno())
        except OSError:
            # Successful UF2 writes normally disconnect the boot volume.
            if Path(current['path'], 'INFO_UF2.TXT').exists():
                raise
    finally:
        if target is not None:
            try:
                target.close()
            except OSError:
                if written != len(data):
                    raise
        if directory_fd is not None:
            os.close(directory_fd)
    return firmware
