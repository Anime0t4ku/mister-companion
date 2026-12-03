import urllib.request
import urllib.error
import json
import re
import time
import threading
import ssl

import certifi

BLUEBRIDGE_RELEASE_URL = "https://api.github.com/repos/Anime0t4ku/MC-BlueBridge/releases"

from core.bluebridge_models import version_key, BLUEBRIDGE_MODELS

def _open_firmware_url(request, timeout):
    try:
        return urllib.request.urlopen(request, timeout=timeout)
    except urllib.error.URLError as exc:
        if not isinstance(exc.reason, ssl.SSLCertVerificationError):
            raise
        context = ssl.create_default_context(cafile=certifi.where())
        return urllib.request.urlopen(request, timeout=timeout, context=context)


def _lookup_bluebridge_release(installed="", opener=None, edition="full"):
    if edition not in BLUEBRIDGE_MODELS: raise ValueError("Invalid BlueBridge edition")
    asset_name = BLUEBRIDGE_MODELS[edition]["asset"]
    opener = opener or _open_firmware_url
    candidates = []
    stable_only = bool(installed and version_key(installed)[3])
    try:
        for page in range(1, 21):
            request = urllib.request.Request(BLUEBRIDGE_RELEASE_URL + "?per_page=100&page=" + str(page), headers={"User-Agent": "MiSTer-Companion-BlueBridge", "Accept": "application/vnd.github+json"})
            with opener(request, timeout=15) as response:
                releases = json.load(response)
            if not isinstance(releases, list):
                return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
            for release in releases:
                if release.get("draft"):
                    continue
                try:
                    key = version_key(release.get("tag_name", ""))
                except ValueError:
                    continue
                if stable_only and (not key[3] or release.get("prerelease")):
                    continue
                for asset in release.get("assets", []):
                    url = asset.get("browser_download_url", "")
                    if asset.get("name") == asset_name and url.startswith("https://github.com/Anime0t4ku/MC-BlueBridge/releases/download/") and 0 < int(asset.get("size", 0)) <= 8 * 1024 * 1024:
                        candidates.append((key, release, asset))
                        break
            if len(releases) < 100:
                break
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
        return {"available": False, "state": "error", "message": f"Unable to check for updates. GitHub returned HTTP {exc.code}."}
    except (OSError, ValueError) as exc:
        return {"available": False, "state": "error", "message": f"Unable to check for updates. {exc}"}
    if not candidates:
        return {"available": False, "state": "unavailable", "message": "Online firmware is not available yet. You can install a local UF2 file below."}
    stable = [c for c in candidates if c[0][3] and not c[1].get("prerelease")]
    key, release, asset = max((stable or candidates) if not installed else candidates, key=lambda c: c[0])
    return {"edition": edition, "asset": asset_name, "available": True, "version": release["tag_name"].lstrip("v"), "url": asset["browser_download_url"], "size": asset["size"], "update_available": not installed or key > version_key(installed)}

def download_bluebridge_release(info):
    if not info.get("available") or not info.get("url", "").startswith("https://github.com/Anime0t4ku/MC-BlueBridge/releases/download/"):
        raise ValueError("No firmware release available")
    request = urllib.request.Request(info["url"], headers={"User-Agent": "MiSTer-Companion-BlueBridge"})
    with _open_firmware_url(request, timeout=60) as response:
        data = response.read(8 * 1024 * 1024 + 1)
    if not data or len(data) > 8 * 1024 * 1024 or len(data) != info["size"]:
        raise ValueError("Incomplete or oversized firmware download")
    return data

_release_cache = {}
_release_cache_lock = threading.RLock()

def bluebridge_release(installed="", opener=None, force=False, edition="full"):
    cache_key = (installed, edition)
    if opener is not None:
        return _lookup_bluebridge_release(installed, opener, edition)
    with _release_cache_lock:
        entry = _release_cache.get(cache_key)
        if not force and entry and time.monotonic() < entry[0]:
            return dict(entry[1])
        info = _lookup_bluebridge_release(installed, edition=edition)
        _release_cache[cache_key] = (time.monotonic() + (300 if info.get("available") else 60), info)
        return dict(info)
