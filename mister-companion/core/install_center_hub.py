"""Schema-v2 catalogue loading and validation. No downloaded executable logic."""
from __future__ import annotations

import copy
import json
import re
import threading
import os
import tempfile
from pathlib import Path
from urllib.parse import urlsplit
import requests
from jsonschema import Draft202012Validator, FormatChecker
from core.app_paths import generated_path
from core.app_info import APP_VERSION
from core.install_center_hub_data import ENTRY_SCHEMA, CATEGORY_SCHEMA, CAPABILITIES, BUNDLED_CATALOG

HUB_RAW_BASE_URL = "https://raw.githubusercontent.com/Anime0t4ku/mistercompanion-installcenter-hub/main/"
HUB_CATALOG_URL = HUB_RAW_BASE_URL + "generated/catalog_full.json"
HUB_CATALOG_MIN_URL = HUB_RAW_BASE_URL + "generated/catalog_min.json"
_VALIDATOR = Draft202012Validator(ENTRY_SCHEMA, format_checker=FormatChecker())
_CATEGORY_VALIDATOR = Draft202012Validator(CATEGORY_SCHEMA, format_checker=FormatChecker())
_OLD = {entry["id"]: entry for entry in BUNDLED_CATALOG["items"]}
_GENERIC = {"install-center.v2", "ini.v1", "downloader.v1", "script.v1", "file.v1",
            "archive.v1", "rom.v1", "wallpaper_pack.v1", "custom.v1"}
_FEATURES = _GENERIC | {"builtin." + key for key in CAPABILITIES["builtin_adapters"]}
_GENERIC_ACTIONS = {"install_update", "uninstall", "check_updates", "choose_install_folder",
                    "open_wallpaper_folder", "install_wallpaper_169", "install_wallpaper_43"}
_LOCK = threading.RLock()
_active = None
MAX_CATALOG = 4 * 1024 * 1024


def require(condition, message):
    if not condition:
        raise ValueError(message)


def safe_url(url):
    require(isinstance(url, str), "Invalid URL")
    u = urlsplit(url)
    require(u.scheme == "https" and u.hostname and not u.username and not u.password
            and not u.fragment and not any(c.isspace() or ord(c) < 32 for c in url)
            and not u.hostname.endswith(".invalid"), "Install Center requires a valid HTTPS source")
    return url


def safe_relative(path):
    require(isinstance(path, str) and path and not path.startswith("/") and "\\" not in path
            and ":" not in path and all(p not in ("", ".", "..") for p in path.split("/"))
            and not any(ord(c) < 32 or ord(c) == 127 for c in path), f"Unsafe path: {path!r}")
    return path


def safe_target(path):
    require(isinstance(path, str) and path.startswith("/media/fat/"), "Target outside SD root")
    safe_relative(path[len("/media/fat/"):])
    return path


def _payload_target(path):
    safe_target(path)
    lower = path.casefold()
    require(lower not in {"/media/fat/mister.ini", "/media/fat/downloader.ini", "/media/fat/update_all.ini"}
            and not lower.startswith("/media/fat/scripts/.config/mister_companion/install_center/"),
            "Protected configuration target: use INI rules")
    return path


def _source(source):
    if source["kind"] == "url":
        safe_url(source["url"])
    else:
        require(bool(source["asset_suffix"]) and "/" not in source["asset_suffix"], "Invalid release asset suffix")


def _asset(path):
    if path is None:
        return
    require(isinstance(path, str), "Invalid asset")
    if path.startswith("https://"):
        safe_url(path)
    else:
        safe_relative(path)
        require(path.startswith("assets/"), "Invalid hub asset path")


def validate_entry(entry):
    errors = list(_VALIDATOR.iter_errors(entry))
    if errors:
        err = errors[0]
        raise ValueError(f"{entry.get('id', '?')}: {list(err.absolute_path)}: {err.message}")
    b = entry["backend"]
    kind = b["kind"]
    require("install-center.v2" in b["requires"] and kind+".v1" in b["requires"], "Missing engine capability")
    require("ini.v1" in b["requires"] or not b["ini"], "Missing INI capability")
    prior = _OLD.get(entry["id"])
    if prior:
        require(all(entry[k] == prior[k] for k in ("handler", "type", "category")), "Existing entry identity changed")
        require(b["kind"] == prior["backend"]["kind"], "Existing engine changed")
        # Never route a specialized installer through an unreviewed generic recipe.
        if prior["backend"]["execution"] == "builtin":
            require(b["execution"] == "builtin", "Existing specialized adapter must remain enabled")
    if b["execution"] == "builtin":
        require(prior is not None and prior["backend"]["execution"] == "builtin", "Unknown built-in entry")
        adapter = b["compatibility"]["adapter_id"]
        require(adapter == b["legacy_handler"] == entry["handler"] and adapter in CAPABILITIES["builtin_adapters"]
                and "builtin."+adapter in b["requires"] and b["compatibility"]["execution_scope"] == "all_operations",
                "Unknown or mismatched built-in adapter")
    elif prior:
        require(b.get("legacy_handler") == prior["handler"] and
                b.get("compatibility", {}).get("adapter_id") == prior["handler"], "Legacy adapter reference changed")
    else:
        require(entry["handler"] == "declarative" and "legacy_handler" not in b and "compatibility" not in b,
                "New entries must use the declarative engine")
    for action in b["actions"]:
        allowed = CAPABILITIES["actions"].get(action)
        require(allowed is not None and (allowed == ["*"] or entry["id"] in allowed), "Unknown action")
    if not prior:
        require(set(b["actions"]) <= _GENERIC_ACTIONS and kind != "custom", "Unsupported new entry action")
        require("install_update" in b["actions"] and "uninstall" in b["actions"], "Missing base actions")
    if "database" in b:
        db = b["database"]
        require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.\-/]*", db["id"]) and
                all(x not in ("", ".", "..") for x in db["id"].split("/")), "Invalid database ID")
        safe_url(db["url"]); safe_url(db["presence_url"])
        require(db["scope"] == "named_only", "Only named Downloader operations are allowed")
        if "shared_with" in db:
            require(b["execution"] == "builtin", "Shared database requires existing adapter")
        if prior:
            require(db["id"] == prior["backend"].get("database", {}).get("id"), "Existing database identity changed")
    for f in b.get("files", []):
        _payload_target(f["path"]); _source(f["source"])
    require(len({x["path"] for x in b.get("files", [])}) == len(b.get("files", [])), "Duplicate file target")
    if "archive" in b:
        _source(b["archive"]["source"])
        for f in b["archive"]["members"]:
            safe_relative(f["member"]); _payload_target(f["path"])
        require(len({x["path"] for x in b["archive"]["members"]}) == len(b["archive"]["members"]), "Duplicate archive target")
    if "wallpaper" in b:
        wall = b["wallpaper"]
        safe_url(wall["database_url"]); safe_url(wall["raw_base"])
        require(wall["target"] == "/media/fat/wallpapers", "Invalid wallpaper target")
        require(wall["variants"] in ([], ["169","43"]) and bool(wall["variants"]) == bool(wall["variant_43_tokens"]),
                "Unsupported wallpaper variants")
    for rule in b["ini"]:
        path = safe_target(rule["file"])
        require(path == "/media/fat/MiSTer.ini" or
                (path.startswith("/media/fat/Scripts/.config/") and path.lower().endswith(".ini")), "INI target not allowed")
        require(not rule["required"] or "repair" in rule["apply_on"], "Required INI rule needs repair")
        require(rule["uninstall"] != "remove_matching_section" or b["execution"] == "builtin", "Whole section removal forbidden")
        require(all(x["section"].casefold() != rule["section"].casefold() for x in rule["legacy_sections"]),
                "Invalid INI migration")
    keys = [(r["file"], r["section"].casefold(), k.casefold()) for r in b["ini"] for k in r["values"]]
    require(len(keys) == len(set(keys)), "Conflicting INI rules")
    detection = b["detection"]
    for path in detection.get("paths", []): safe_target(path)
    if detection["method"] == "file_exists" or detection.get("marker_selection") == "explicit":
        require(detection.get("paths") and "match" in detection, "Missing detection paths")
    if b["update"]["method"] == "script_version":
        safe_url(b["update"]["source_url"]); safe_target(b["update"]["version_path"])
    require((b["update"]["method"] != "none") == b["update"]["enabled"], "Invalid update policy")
    if b["execution"] == "declarative":
        expected = {"downloader": ("database_markers","named_database","named_database"),
                    "rom": ("rom_manifest","rom_manifest_version","rom_manifest"),
                    "wallpaper_pack": ("wallpaper_inventory","wallpaper_missing","wallpaper_inventory")}
        if kind in expected:
            require((detection["method"], b["update"]["method"], b["uninstall"]["method"]) == expected[kind],
                    "Incompatible engine policies")
        if kind in {"file","script","archive"}:
            require(detection["method"] == "file_exists" and b["uninstall"]["method"] == "tracked_files"
                    and b["update"]["method"] in {"none","manifest_version","script_version"}, "Invalid file policies")
            paths = {f["path"] for f in b.get("files",[]) + b.get("archive",{}).get("members",[])}
            require(set(detection["paths"]) <= paths, "Detection must refer to installed files")
            if b["update"]["method"] == "manifest_version":
                require(bool(entry.get("version")), "Missing project version")
        if kind == "rom":
            require(entry["type"] == "rom", "ROM engine requires ROM type")
        if kind == "wallpaper_pack":
            require(entry["type"] == "wallpaper_pack", "Wallpaper engine requires wallpaper type")
        # ROM/wallpaper installers keep their existing manifests. INI is supported by
        # downloader/script/file/archive engines only, not silently ignored.
        require(kind not in {"rom","wallpaper_pack"} or not b["ini"], "INI unsupported for this engine")
    require((entry["category"] == "roms") == (kind == "rom"), "ROM category mismatch")
    require((entry["category"] == "wallpaper_packs") == (kind == "wallpaper_pack"), "Wallpaper category mismatch")
    if entry["type"] == "rom":
        require(kind == "rom", "Invalid ROM engine")
        safe_url(entry["download"]["url"])
        safe_relative(entry["default_install_path"].lstrip("/"))
        if "filename" in entry["download"]:
            name = safe_relative(entry["download"]["filename"])
            require("/" not in name, "ROM filename must be a basename")
        require(entry["redistribution_status"] in {"license","public_domain","permission","official_source_only"},
                "Missing ROM redistribution basis")
    if entry["type"] == "wallpaper_pack": require(kind == "wallpaper_pack", "Invalid wallpaper engine")
    for key in ("thumbnail","resolved_thumbnail"): _asset(entry.get(key))
    for image in entry.get("gallery",[]): _asset(image)
    return entry


def validate_catalog(catalog):
    require(isinstance(catalog, dict) and catalog.get("schema_version") == 2, "Unsupported Install Center schema")
    minimum = catalog.get("minimum_app_version")
    require(isinstance(minimum, str) and re.fullmatch(r"v?\d+\.\d+\.\d+", minimum), "Invalid minimum app version")
    version = lambda v: tuple(int(n) for n in re.match(r"v?(\d+)\.(\d+)\.(\d+)", v).groups())
    require(version(APP_VERSION) >= version(minimum), "Catalogue needs a newer MiSTer Companion version")
    require(isinstance(catalog.get("items"), list) and 0 < len(catalog["items"]) <= 2000, "Invalid catalog entries")
    _CATEGORY_VALIDATOR.validate({"schema_version": 2, "categories": catalog["categories"]})
    categories = [x["id"] for x in catalog["categories"]]
    require(len(categories)==len(set(categories)), "Duplicate category")
    for category in catalog["categories"]: _asset(category.get("default_thumbnail"))
    seen = set(); databases = {}; published = []
    for entry in catalog["items"]:
        require(isinstance(entry, dict) and isinstance(entry.get("id"), str), "Invalid entry")
        item_id = entry["id"]
        require(item_id not in seen, "Duplicate entry")
        seen.add(item_id)
        if entry.get("visibility") != "public":
            continue
        required = entry.get("backend", {}).get("requires")
        require(isinstance(required, list) and all(isinstance(v,str) for v in required), "Invalid capabilities")
        if set(required) - _FEATURES:
            continue  # newer client capability: never route to a legacy installer
        validate_entry(entry)
        require(entry["category"] in categories, "Unknown category")
        db = entry["backend"].get("database")
        if db: databases.setdefault(db["id"],[]).append((item_id,db.get("shared_with")))
        published.append(entry)
    for db, entries in databases.items():
        owners = [id for id,shared in entries if not shared]
        require(len(owners)==1 and all(shared is None or shared==owners[0] for _,shared in entries),
                f"Duplicate or orphan database: {db}")
    require(published, "No supported public entries")
    result = copy.deepcopy(catalog)
    result["items"] = copy.deepcopy(published)
    return result


def decode_json(data):
    def pairs(xs):
        result = {}
        for k,v in xs:
            require(k not in result, "Duplicate JSON key")
            result[k] = v
        return result
    return json.loads(data, object_pairs_hook=pairs)


def download_bytes(url, *, limit=MAX_CATALOG, timeout=20):
    safe_url(url)
    with requests.get(url, timeout=timeout, stream=True, headers={"User-Agent":"MiSTer-Companion/Install-Center"}) as resp:
        resp.raise_for_status()
        safe_url(resp.url)
        require(all(urlsplit(r.url).scheme == "https" for r in resp.history), "Insecure redirect")
        result = bytearray()
        for chunk in resp.iter_content(64*1024):
            result.extend(chunk)
            require(len(result)<=limit, "Download exceeds size limit")
        return bytes(result)


def _cache_path():
    return generated_path("install_center", "catalog_v2.json")


def _save_cache(data):
    path = _cache_path()
    temp = None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
            temp = Path(handle.name)
            handle.write(data)
        os.replace(temp,path)
    except OSError:
        pass
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)


def load_catalog():
    global _active
    with _LOCK:
        for url in (HUB_CATALOG_URL, HUB_CATALOG_MIN_URL):
            try:
                raw = download_bytes(url)
                catalog = validate_catalog(decode_json(raw))
                _save_cache(raw)
                catalog["source"] = url
                _active = copy.deepcopy(catalog)
                return catalog
            except Exception:
                continue
        try:
            path = _cache_path()
            require(path.stat().st_size <= MAX_CATALOG, "Cache too large")
            catalog = validate_catalog(decode_json(path.read_bytes()))
            catalog["source"] = "cached"
        except Exception:
            catalog = validate_catalog(copy.deepcopy(BUNDLED_CATALOG))
            catalog["source"] = "bundled"
        _active = copy.deepcopy(catalog)
        return catalog


def known_database_sources():
    """No network request in the Update All dialog; use the last valid hub or bundle."""
    with _LOCK:
        catalog = _active
        if catalog is None:
            try:
                path = _cache_path()
                require(path.stat().st_size <= MAX_CATALOG, "Cache too large")
                catalog = validate_catalog(decode_json(path.read_bytes()))
            except Exception:
                catalog = BUNDLED_CATALOG
        return [(x["backend"]["database"]["id"],x["name"]) for x in catalog["items"]
                if x["backend"].get("database") and not x["backend"]["database"].get("shared_with")]


def declarative(item, kind=None):
    b = item.get("backend") or {}
    return b.get("execution") == "declarative" and (kind is None or b.get("kind")==kind)


def generic_new(item):
    return declarative(item) and item.get("handler") == "declarative"


def supports_action(item, action):
    b = item.get("backend")
    return action in b.get("actions",[]) if b else None


def wallpaper_variants(item):
    b = item.get("backend") or {}
    if declarative(item, "wallpaper_pack"):
        return bool(b.get("wallpaper",{}).get("variants"))
    return item.get("id") == "ranny_snice_wallpapers" or item.get("handler") == "ranny_snice_wallpapers"
