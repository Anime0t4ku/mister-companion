"""Shared Full/Lite identity, capabilities, versions and UF2 validation."""
import re
import struct

BLUEBRIDGE_MODELS = {
    'full': {'edition': 'full', 'hardware': 'Pico 2 W', 'family': 'RP2350', 'marker': 'MCBLUEBRIDGE', 'board': 'PICO2W', 'asset': 'mc_bluebridge.uf2', 'label': 'Pico 2 W (Full)', 'flash_end': 0x103f0000},
    'lite': {'edition': 'lite', 'hardware': 'Pico W', 'family': 'RP2040', 'marker': 'MCBLUEBRIDGE_LITE', 'board': 'PICOW', 'asset': 'mc_bluebridge_lite.uf2', 'label': 'Pico W (Lite)', 'flash_end': 0x101f0000},
}
LITE_EXCLUDED_FEATURES = {'multi_controller_mode', 'multi_controller_diagnostics', 'controller_output_override', 'native_xinput_modes', 'turbo', 'macros', 'profile_tuning', 'output_selection'}

def bluebridge_identity(data):
    fields = str(data.get('firmware_id', '')).split('|')
    if data.get('protocol') != 2 or len(fields) < 3 or not fields[1]:
        raise ValueError('This device is not a compatible MC BlueBridge adapter')
    for edition, model in BLUEBRIDGE_MODELS.items():
        if data.get('hardware') == model['hardware'] and fields[0] == model['marker'] and fields[2] == model['board'] and data.get('edition', edition) == edition:
            return dict(model)
    raise ValueError('BlueBridge hardware and firmware identity do not match')

def bluebridge_display_identity(data):
    # Older Remote daemons support only Full and did not forward firmware_id.
    # This fallback is for display only, never for UF2 validation or flashing.
    if not data.get('firmware_id') and data.get('protocol') == 2 and data.get('hardware') == 'Pico 2 W':
        return dict(BLUEBRIDGE_MODELS['full'])
    return bluebridge_identity(data)


def is_bluebridge_lite(data):
    return data.get('edition') == 'lite' or str(data.get('firmware_id', '')).startswith('MCBLUEBRIDGE_LITE|')

def bluebridge_feature(data, feature):
    if is_bluebridge_lite(data) and feature in LITE_EXCLUDED_FEATURES:
        return False
    caps = data.get('capabilities', {})
    if feature in caps:
        return caps[feature] is True
    return feature in ('turbo', 'macros', 'profile_tuning', 'output_selection')

def version_key(value):
    text = str(value).strip()
    text = re.sub(r'\s+(alpha|beta|rc)[.-]?(\d+)$', r'-\1.\2', text, flags=re.I)
    match = re.fullmatch(r'v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?', text)
    if not match:
        raise ValueError('Invalid firmware version: ' + str(value))
    pre = match.group(4)
    if pre:
        pre = re.sub(r'^(alpha|beta|rc)[.-]?(\d+)$', r'\1.\2', pre.lower(), flags=re.I)
    identifiers = tuple((0, int(p)) if p.isdigit() else (1, p) for p in (pre or '').split('.'))
    return tuple(int(match.group(i)) for i in (1, 2, 3)) + (1 if pre is None else 0, identifiers)

def inspect_bluebridge_uf2(data):
    if not data or len(data) % 512 or len(data) > 8 * 1024 * 1024:
        raise ValueError('Invalid UF2 file size')
    chunks, groups, families, seen = [], {}, set(), set()
    for offset in range(0, len(data), 512):
        block = data[offset:offset + 512]
        magic0, magic1, flags, target, size, number, count, family = struct.unpack_from('<8I', block)
        if (magic0, magic1, struct.unpack_from('<I', block, 508)[0]) != (0x0a324655, 0x9e5d5157, 0x0ab16f30):
            raise ValueError('Invalid UF2 block')
        if not 0 < size <= 476 or not count or number >= count or not flags & 0x2000:
            raise ValueError('Invalid UF2 payload or block sequence')
        compatibility = (offset == 0 and family == 0xe48bff57 and flags in (0x2000, 0xa000) and size == 256 and number == 0 and count == 2 and 0x10000000 <= target < 0x12000000 and target % 256 == 0 and block[32:288] == b'\xef' * 256 and (not flags & 0x8000 or struct.unpack_from('<I', block, 288)[0] == 0x9957e304))
        if compatibility:
            continue
        if family not in (0xe48bff56, 0xe48bff59, 0xe48bff5b) or flags & 1:
            raise ValueError('Unsupported UF2 device family or non-flash payload')
        key = (family, number)
        if key in seen:
            raise ValueError('Duplicate UF2 block')
        seen.add(key)
        groups.setdefault((family, count), set()).add(number)
        families.add(family)
        chunks.append((target, block[32:32 + size]))
    if not groups:
        raise ValueError('UF2 contains no firmware blocks')
    total = sum(len(numbers) for numbers in groups.values())
    counts = {count for family, count in groups}
    complete = all(len(numbers) == count for (family, count), numbers in groups.items())
    global_complete = len(counts) == 1 and next(iter(counts)) == total and len({n for numbers in groups.values() for n in numbers}) == total
    if not complete and not global_complete:
        raise ValueError('Incomplete UF2 block sequence')
    if 0xe48bff56 in families and families != {0xe48bff56}:
        raise ValueError('UF2 mixes Full and Lite device families')
    edition = 'lite' if families == {0xe48bff56} else 'full'
    model = BLUEBRIDGE_MODELS[edition]
    image, end = bytearray(), None
    for address, payload in sorted(chunks):
        if address < 0x10000000 or address + len(payload) > model['flash_end'] or (end is not None and address < end):
            raise ValueError('UF2 payload overlaps or exceeds firmware flash storage')
        if end is not None and address != end:
            image.extend(b'\x00')
        image.extend(payload)
        end = address + len(payload)
    pattern = rb'(MCBLUEBRIDGE(?:_LITE)?)\|([^|\x00\r\n]{1,80})\|(PICO2W|PICOW)\|SCHEMA=([0-9]+)'
    markers = set(re.findall(pattern, bytes(image)))
    if len(markers) > 1:
        raise ValueError('UF2 contains conflicting firmware identities')
    schema = None
    if markers:
        marker, raw_version, board, raw_schema = next(iter(markers))
        if marker.decode('ascii') != model['marker'] or board.decode('ascii') != model['board']:
            raise ValueError('UF2 firmware identity does not match its device family')
        version, schema = raw_version.decode('ascii'), int(raw_schema)
        version_key(version)
    elif edition == 'full' and b'MC BlueBridge' in image and b'MCBLUEBRIDGE_LITE|' not in image:
        # Preserve compatibility with older Full firmware predating the marker.
        versions = [v.decode('ascii') for v in re.findall(rb'(?<![0-9])[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?![0-9])', image)]
        if not versions:
            raise ValueError('Unable to identify BlueBridge firmware version')
        version = max(versions, key=version_key)
    else:
        raise ValueError('Unable to identify this file as MC BlueBridge firmware')
    return dict(model, version=version, config_schema=schema, size=len(data))

def inspect_connected_bluebridge_firmware(data, current):
    info = inspect_bluebridge_uf2(data)
    if not current.get('detected'):
        raise RuntimeError('MC BlueBridge not detected')
    model = bluebridge_identity(current)
    if info['edition'] != model['edition']:
        raise ValueError('This UF2 is for %s; the connected adapter is %s' % (info['label'], model['label']))
    current_version = str(current.get('firmware', '0.0.0'))
    a, b = version_key(info['version']), version_key(current_version)
    info.update(current_version=current_version, relation='newer' if a > b else 'same' if a == b else 'older')
    return info
