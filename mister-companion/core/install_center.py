from core.extras_mister_emby import (get_misteremby_status, install_or_update_misteremby, install_or_update_misteremby_local, uninstall_misteremby, uninstall_misteremby_local)
import io
import json
import re
import shlex
import time
import tempfile
import zipfile
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

from core import install_center_hub as hub
from core import install_center_recipes as recipes
from core.file_browser import join_remote_path, normalize_remote_path, ensure_remote_dir
from core.scripts_actions import (
    get_scripts_status,
    get_scripts_status_local,
    get_syncthing_status,
    get_syncthing_status_local,
    get_ra_viewer_status,
    get_ra_viewer_status_local,
    install_update_all,
    install_update_all_local,
    uninstall_update_all,
    uninstall_update_all_local,
    get_zaparoo_update_status,
    get_zaparoo_update_status_local,
    install_zaparoo,
    install_zaparoo_local,
    uninstall_zaparoo,
    uninstall_zaparoo_local,
    install_migrate_sd,
    install_migrate_sd_local,
    uninstall_migrate_sd,
    uninstall_migrate_sd_local,
    install_cifs_mount,
    install_cifs_mount_local,
    get_cifs_update_status,
    uninstall_cifs_mount,
    uninstall_cifs_mount_local,
    install_auto_time,
    install_auto_time_local,
    uninstall_auto_time,
    uninstall_auto_time_local,
    install_cd_game_organizer,
    install_cd_game_organizer_local,
    uninstall_cd_game_organizer,
    uninstall_cd_game_organizer_local,
    install_dav_browser,
    install_dav_browser_local,
    uninstall_dav_browser,
    uninstall_dav_browser_local,
    install_ftp_save_sync,
    install_ftp_save_sync_local,
    uninstall_ftp_save_sync,
    uninstall_ftp_save_sync_local,
    install_static_wallpaper,
    install_static_wallpaper_local,
    uninstall_static_wallpaper,
    uninstall_static_wallpaper_local,
    install_syncthing,
    install_syncthing_local,
    uninstall_syncthing,
    uninstall_syncthing_local,
    install_ra_viewer,
    install_ra_viewer_local,
    uninstall_ra_viewer,
    uninstall_ra_viewer_local,
)
from core.extras_3s_arm import (
    get_3sx_status,
    get_3sx_status_local,
    install_or_update_3sx,
    install_or_update_3sx_local,
    uninstall_3sx,
    uninstall_3sx_local,
)
from core.extras_sonic_mania import (
    get_sonic_mania_status,
    get_sonic_mania_status_local,
    install_or_update_sonic_mania,
    install_or_update_sonic_mania_local,
    uninstall_sonic_mania,
    uninstall_sonic_mania_local,
)
from core.extras_mister_quake import (
    get_mister_quake_status,
    get_mister_quake_status_local,
    install_or_update_mister_quake,
    install_or_update_mister_quake_local,
    uninstall_mister_quake,
    uninstall_mister_quake_local,
)
from core.extras_mister_duke3d import (
    get_mister_duke3d_status,
    get_mister_duke3d_status_local,
    install_or_update_mister_duke3d,
    install_or_update_mister_duke3d_local,
    uninstall_mister_duke3d,
    uninstall_mister_duke3d_local,
)
from core.extras_zaparoo_launcher import (
    get_zaparoo_launcher_status,
    get_zaparoo_launcher_status_local,
    install_or_update_zaparoo_launcher,
    install_or_update_zaparoo_launcher_local,
    uninstall_zaparoo_launcher,
    uninstall_zaparoo_launcher_local,
)
from core.extras_mms2_gb_core import (
    get_mms2_gb_core_status,
    get_mms2_gb_core_status_local,
    install_or_update_mms2_gb_core,
    install_or_update_mms2_gb_core_local,
    uninstall_mms2_gb_core,
    uninstall_mms2_gb_core_local,
)
from core.extras_paprium_megadrive import (
    get_paprium_megadrive_status,
    get_paprium_megadrive_status_local,
    install_or_update_paprium_megadrive,
    install_or_update_paprium_megadrive_local,
    uninstall_paprium_megadrive,
    uninstall_paprium_megadrive_local,
)
from core.extras_megavgmdrive import (
    get_megavgmdrive_status,
    get_megavgmdrive_status_local,
    install_or_update_megavgmdrive,
    install_or_update_megavgmdrive_local,
    uninstall_megavgmdrive,
    uninstall_megavgmdrive_local,
)
from core.extras_dreamster import (
    get_dreamster_status,
    get_dreamster_status_local,
    install_or_update_dreamster,
    install_or_update_dreamster_local,
    uninstall_dreamster,
    uninstall_dreamster_local,
)
from core.extras_ra_cores import (
    get_ra_cores_status,
    get_ra_cores_status_local,
    install_or_update_ra_cores,
    install_or_update_ra_cores_local,
    uninstall_ra_cores,
    uninstall_ra_cores_local,
)
from core.extras_physical_disc import (
    get_physical_disc_status,
    get_physical_disc_status_local,
    install_or_update_physical_disc,
    install_or_update_physical_disc_local,
    uninstall_physical_disc,
    uninstall_physical_disc_local,
)

from core.scripts_misterfin import (
    install_or_update_misterfin,
    install_or_update_misterfin_local,
    uninstall_misterfin,
    uninstall_misterfin_local,
)
from core.scripts_mister_monitor import (
    install_or_update_mister_monitor,
    install_or_update_mister_monitor_local,
    uninstall_mister_monitor,
    uninstall_mister_monitor_local,
)
from core.scripts_user_profiles import (
    install_or_update_user_profiles,
    install_or_update_user_profiles_local,
    uninstall_user_profiles,
    uninstall_user_profiles_local,
)
from core.scripts_collection_launcher import (
    install_or_update_collection_launcher,
    install_or_update_collection_launcher_local,
    uninstall_collection_launcher,
    uninstall_collection_launcher_local,
)
from core.scripts_mister_hifi import (
    install_or_update_mister_hifi,
    install_or_update_mister_hifi_local,
    uninstall_mister_hifi,
    uninstall_mister_hifi_local,
)
from core.scripts_disc_tools import (
    install_or_update_disc_tools,
    install_or_update_disc_tools_local,
    uninstall_disc_tools,
    uninstall_disc_tools_local,
)
from core.extras_solarus import (
    get_solarus_status,
    get_solarus_status_local,
    install_or_update_solarus,
    install_or_update_solarus_local,
    uninstall_solarus,
    uninstall_solarus_local,
)
from core.extras_mister_dvd import (
    get_mister_dvd_status,
    get_mister_dvd_status_local,
    install_or_update_mister_dvd,
    install_or_update_mister_dvd_local,
    uninstall_mister_dvd,
    uninstall_mister_dvd_local,
)
from core.extras_dvd_player import (
    get_dvd_player_status,
    get_dvd_player_status_local,
    install_or_update_dvd_player,
    install_or_update_dvd_player_local,
    uninstall_dvd_player,
    uninstall_dvd_player_local,
)
from core.extras_misterzine_frontend import (
    get_misterzine_frontend_status,
    get_misterzine_frontend_status_local,
    install_or_update_misterzine_frontend,
    install_or_update_misterzine_frontend_local,
    uninstall_misterzine_frontend,
    uninstall_misterzine_frontend_local,
)

from core.scripts_version_check import apply_script_update_status, supports_script_update_check
from core.downloader_backend import (
    check_named_databases_online,
    check_named_databases_local,
    inspect_named_databases_online,
    inspect_named_databases_local,
    cache_database_registration_online,
    cache_database_registration_local,
    database_registered_online,
    database_registered_local,
    adopt_database_source_online,
    adopt_database_source_local,
)

from core.wallpapers import (
    build_install_state,
    _fetch_db_items,
    fetch_ot4ku_wallpapers,
    fetch_pcn_premium_wallpapers,
    fetch_pcn_wallpapers,
    fetch_ranny_wallpapers,
    get_installed_wallpapers,
    get_installed_wallpapers_local,
    install_wallpaper_items,
    install_wallpaper_items_local,
    open_wallpaper_folder_local,
    open_wallpaper_folder_on_host,
    remove_installed_wallpapers,
    remove_installed_wallpapers_local,
    wallpaper_folder_exists,
)

HUB_RAW_BASE_URL = hub.HUB_RAW_BASE_URL
HUB_CATALOG_URL = hub.HUB_CATALOG_URL
HUB_CATALOG_MIN_URL = hub.HUB_CATALOG_MIN_URL
ROM_MANIFEST_REMOTE_PATH = "/media/fat/Scripts/.config/mister_companion/install_center/installed_roms.json"

DOWNLOADER_HANDLER_DATABASES = {
    "mister_emby": "freemchr/misteremby",
    "zaparoo": "ZaparooProject/Zaparoo_MiSTer",
    "retroachievement_cores": "theypsilon/RetroAchievementsDB_MiSTer",
    "3s_arm": "MultiDatabases/3s-arm",
    "3sx_mister": "MultiDatabases/3s-arm",
    "dreamster": "MultiDatabases/dreamster",
    "mister_duke3d": "MultiDatabases/duke3d",
    "mister_quake": "MultiDatabases/mister-quake",
    "mms2_gb_core": "MultiDatabases/mms2-gb",
    "paprium_megadrive": "MultiDatabases/paprium",
    "sonic_mania_mister": "MultiDatabases/sonic-mania",
    "megavgmdrive": "MultiDatabases/megavgmdrive",
    "physical_disc_cores": "MultiDatabases/physical-disc",
    "misterfin": "MultiDatabases/misterfin",
    "mister_monitor": "chipster6502/MiSTer_monitor_DB",
    "user_profiles": "BertSVG/MiSTer_FPGA_User_Profiles",
    "collection_launcher": "MultiDatabases/collection-launcher",
    "mister_hifi": "MultiDatabases/mister-hifi",
    "disc_tools": "MultiDatabases/disc-tools",
    "solarus": "MultiDatabases/solarus",
    "mister_dvd": "MultiDatabases/mister-dvd",
    "dvd_player": "MultiDatabases/dvd-player",
    "misterzine_frontend": "misterzine",
}

UPDATE_CHECK_EXCLUDED_HANDLERS = {"zaparoo_frontend"}


_DOWNLOADER_MARKER_CACHE = {}


def database_id(item: dict) -> str | None:
    if hub.declarative(item, "downloader"):
        return item["backend"]["database"]["id"]
    return DOWNLOADER_HANDLER_DATABASES.get(item.get("handler") or item.get("id"))


def database_recipe(item: dict) -> dict | None:
    db_id = database_id(item)
    if db_id and (item.get("backend") or {}).get("database"):
        return item["backend"]
    return None


def batch_database_item(item: dict, legacy_handlers=()) -> bool:
    if hub.declarative(item, "downloader"):
        b = item["backend"]
        # INI-bearing operations require real pre/post ordering and rollback;
        # run these individually rather than deferring their Downloader step.
        return bool(b["database"]["batch"] and not b["ini"] and not b.get("result"))
    if item.get("backend", {}).get("database"):
        return bool(item["backend"]["database"]["batch"])
    return (item.get("handler") or item.get("id")) in legacy_handlers


def _mode_allowed(item, context):
    b = item.get("backend")
    return not b or ("sd_card" if context.offline else "online") in b["modes"]


def _unavailable_status(reason="Status unknown"):
    return {"state":"unknown","status_text":reason,"installed":False,"update_available":False,
            "install_enabled":False,"uninstall_enabled":False}


def _downloader_database_url(db_id: str) -> str | None:
    db_id = str(db_id or "").strip()
    if db_id == "freemchr/misteremby":
        return "https://raw.githubusercontent.com/freemchr/MiSTerEmby/db/db.json"
    if db_id.startswith("MultiDatabases/"):
        slug = db_id.split("/", 1)[1]
        return f"https://raw.githubusercontent.com/theypsilon/MultiDatabases_MiSTer/db/{slug}/db.json"
    if db_id == "ZaparooProject/Zaparoo_MiSTer":
        return "https://raw.githubusercontent.com/ZaparooProject/Zaparoo_MiSTer/db/db.json.zip"
    if db_id == "theypsilon/RetroAchievementsDB_MiSTer":
        return "https://raw.githubusercontent.com/theypsilon/RetroAchievementsDB_MiSTer/db/db.json.zip"
    if db_id == "BertSVG/MiSTer_FPGA_User_Profiles":
        return "https://raw.githubusercontent.com/BertSVG/MiSTer_FPGA_User_Profiles/db/db.json.zip"
    if db_id == "chipster6502/MiSTer_monitor_DB":
        return "https://raw.githubusercontent.com/chipster6502/MiSTer_monitor_DB/db/db.json.zip"
    if db_id == "misterzine":
        return "https://github.com/matijaerceg/misterzine-on-device/releases/latest/download/misterzine.json.zip"
    return None


def _adopt_downloader_database_if_missing(context: "InstallCenterContext", db_id: str, item=None) -> bool:
    b = database_recipe(item or {})
    if b and hub.generic_new(item):
        db_url = b["database"]["url"]
        filter_value = b["database"]["filter"]
    else:
        db_url = _downloader_database_url(db_id)
        filter_value = None
    if not db_url:
        return False
    if context.offline:
        return adopt_database_source_local(context.sd_root, db_id, db_url, filter_value)
    return adopt_database_source_online(context.connection, db_id, db_url, filter_value)


def _read_downloader_database(url: str, timeout: int = 8) -> dict:
    data = hub.download_bytes(url, timeout=timeout, limit=64*1024*1024)
    if url.lower().endswith(".zip"):
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            names = [name for name in archive.namelist() if name.lower().endswith(".json")]
            if not names:
                raise ValueError("Downloader database archive contains no JSON file")
            if archive.getinfo(names[0]).file_size > 64*1024*1024:
                raise ValueError("Downloader database exceeds size limit")
            data = archive.read(names[0])
    return hub.decode_json(data)


def _downloader_database_file_paths(payload: dict) -> list[str]:
    paths = []
    files = payload.get("files") or {}
    if isinstance(files, dict):
        paths.extend(str(path) for path in files.keys())
    archives = payload.get("archives") or {}
    if isinstance(archives, dict):
        for archive in archives.values():
            if not isinstance(archive, dict):
                continue
            summary = archive.get("summary_inline") or {}
            archive_files = summary.get("files") or {}
            if isinstance(archive_files, dict):
                paths.extend(str(path) for path in archive_files.keys())
    cleaned = []
    seen = set()
    for raw_path in paths:
        path = raw_path.replace("\\", "/").lstrip("/")
        if path.startswith("media/fat/"):
            path = path[len("media/fat/"):]
        if not path or path in seen:
            continue
        try:
            hub.safe_relative(path)
        except ValueError:
            continue
        seen.add(path)
        cleaned.append(path)
    return cleaned


def _downloader_presence_markers(db_id: str, backend=None) -> list[str]:
    detection = (backend or {}).get("detection", {})
    if detection.get("marker_selection") == "explicit":
        return [path[len("/media/fat/"):] for path in detection["paths"]]
    database = (backend or {}).get("database", {})
    url = database.get("presence_url") or _downloader_database_url(db_id)
    if not url:
        return []
    key = (db_id, url)
    cached = _DOWNLOADER_MARKER_CACHE.get(key)
    if cached and time.monotonic() - cached[0] < 300:
        return list(cached[1])
    payload = _read_downloader_database(url)
    candidates = _downloader_database_file_paths(payload)
    ignored_names = {"readme", "readme.md", "license", "license.txt", "changelog", "changelog.md"}
    useful = [
        path for path in candidates
        if Path(path).name.lower() not in ignored_names
        and not Path(path).name.lower().endswith((".example", ".example.json", ".sample", ".sample.json"))
    ] or candidates
    useful.sort(key=lambda path: (path.count("/"), len(path), path.lower()))
    markers = useful[:3]
    _DOWNLOADER_MARKER_CACHE[key] = (time.monotonic(), markers)
    return list(markers)


def _load_downloader_presence_markers(db_ids, backends=None) -> dict[str, list[str]]:
    ids = list(dict.fromkeys(str(db_id).strip() for db_id in db_ids if str(db_id).strip()))
    result = {}
    if not ids:
        return result
    backends = backends or {}
    with ThreadPoolExecutor(max_workers=min(8, len(ids))) as executor:
        jobs = {db_id: executor.submit(_downloader_presence_markers, db_id, backends.get(db_id)) for db_id in ids}
        for db_id, job in jobs.items():
            try:
                result[db_id] = job.result()
            except Exception:
                result[db_id] = []
    return result


def _downloader_presence_paths(markers, *, sd_root=None) -> list[str | Path]:
    """Resolve the exact same Downloader JSON markers for either filesystem backend."""
    if sd_root is None:
        return ["/media/fat/" + str(marker).lstrip("/") for marker in markers]
    root = Path(sd_root).expanduser().resolve()
    return [root / str(marker).lstrip("/") for marker in markers]


def _cheap_downloader_presence_online(connection, db_ids, markers_by_db=None, backends=None) -> dict:
    # Marker selection is shared with offline mode; only the filesystem backend differs.
    backends = backends or {}
    markers_by_db = markers_by_db if markers_by_db is not None else _load_downloader_presence_markers(db_ids, backends)
    commands = []
    indexed_ids = []
    for db_id in db_ids:
        markers = markers_by_db.get(db_id) or []
        if not markers:
            continue
        remote_paths = _downloader_presence_paths(markers)
        joiner = " && " if backends.get(db_id, {}).get("detection", {}).get("match") == "all" else " || "
        tests = joiner.join(f"[ -e {shlex.quote(str(path))} ]" for path in remote_paths)
        index = len(indexed_ids)
        indexed_ids.append(db_id)
        commands.append(f"if {tests}; then printf 'MCDB\t{index}\t1\n'; else printf 'MCDB\t{index}\t0\n'; fi")
    states = {db_id: {"installed": False, "update_available": False, "recognized": False} for db_id in db_ids}
    if not commands:
        return states
    output = connection.run_command("; ".join(commands)) or ""
    for line in str(output).splitlines():
        parts = line.strip().split("\t")
        if len(parts) != 3 or parts[0] != "MCDB":
            continue
        try:
            db_id = indexed_ids[int(parts[1])]
        except (ValueError, IndexError):
            continue
        states[db_id] = {"installed": parts[2] == "1", "update_available": False, "recognized": True}
    return states


def _cheap_downloader_presence_local(sd_root, db_ids, markers_by_db=None, backends=None) -> dict:
    # This deliberately mirrors _cheap_downloader_presence_online: same JSON-derived
    # marker set and "any marker exists" rule, with /media/fat replaced by the
    # selected SD-card root.
    backends = backends or {}
    markers_by_db = markers_by_db if markers_by_db is not None else _load_downloader_presence_markers(db_ids, backends)
    states = {}
    for db_id in db_ids:
        markers = markers_by_db.get(db_id) or []
        if not markers:
            states[db_id] = {"installed": False, "update_available": False, "recognized": False}
            continue
        local_paths = _downloader_presence_paths(markers, sd_root=sd_root)
        predicate = all if backends.get(db_id, {}).get("detection", {}).get("match") == "all" else any
        installed = predicate(Path(path).exists() for path in local_paths)
        states[db_id] = {"installed": installed, "update_available": False, "recognized": True}
    return states

CATEGORY_FALLBACK = [
    {"id": "scripts", "name": "Scripts", "description": "Add extra functionality to your standard MiSTer FPGA setup through useful scripts and utilities.", "sort_order": 10},
    {"id": "cores", "name": "Cores", "description": "Custom and alternative cores that add features, improve compatibility, or offer different behavior from the standard MiSTer cores.", "sort_order": 20},
    {"id": "extras", "name": "Extras", "description": "MiSTer ARM ports, frontends, and additional tools that expand what your MiSTer setup can do.", "sort_order": 30},
    {"id": "roms", "name": "ROMs", "description": "Free homebrew games and demos for retro systems supported by MiSTer.", "sort_order": 40, "hide_when_empty": True},
    {"id": "wallpaper_packs", "name": "Wallpaper Packs", "description": "MiSTer wallpaper packs for customizing the look of your MiSTer menu.", "sort_order": 50},
]

FALLBACK_ITEMS = [
    ("mister_emby", "extras", "extra", "mister_emby", "MiSTerEmby", "freemchr", "Browse movies, TV, music and music videos from an Emby server on MiSTer, including CRT playback. The server handles transcoding."),
    ("update_all", "scripts", "script", "update_all", "update_all", "theypsilon", "update_all keeps your MiSTer FPGA setup up to date by downloading cores, scripts, databases, tools, and optional community content from configured update sources."),
    ("misterfin", "scripts", "script", "misterfin", "MiSTerFin", "MiSTerFin project", "MiSTerFin is a Jellyfin media client for MiSTer. It runs as ARM software from the Scripts menu on the standard menu core, uses the regular MiSTer framebuffer, and plays server-transcoded media through its bundled mplayer-arm."),
    ("mister_monitor", "scripts", "script", "mister_monitor", "MiSTer Monitor", "chipster6502", "Displays real-time game artwork and system information from MiSTer on supported ESP32-based screens."),
    ("user_profiles", "scripts", "script", "user_profiles", "User Profiles", "BertSVG", "Adds user profiles to the MiSTer FPGA Project."),
    ("collection_launcher", "scripts", "script", "collection_launcher", "Collection Launcher", "Anime0t4ku", "Launch a GUI for user defined Game Collections."),
    ("mister_hifi", "scripts", "script", "mister_hifi", "MiSTer Hi-Fi", "Anime0t4ku", "A Music Player with lossless audio formats support for MiSTer FPGA."),
    ("disc_tools", "scripts", "script", "disc_tools", "Disc Tools", "Anime0t4ku", "Rip and burn optical discs directly on MiSTer FPGA."),
    ("zaparoo", "scripts", "script", "zaparoo", "Zaparoo", "Zaparoo Project", "Zaparoo lets you launch games, media, scripts, and other MiSTer content by scanning NFC cards, tags, barcodes, or other supported readers. It also allows MiSTer Companion to launch games remotely from the ZapScripts tab."),
    ("migrate_sd", "scripts", "script", "migrate_sd", "migrate_sd", "theypsilon", "migrate_sd helps migrate an existing MiSTer SD card setup to another SD card, such as when moving to a larger card."),
    ("cifs_mount", "scripts", "script", "cifs_mount", "cifs_mount", "MiSTer community", "cifs_mount connects your MiSTer to a shared network folder, such as a NAS or PC share, so games and files can be accessed over your local network."),
    ("auto_time", "scripts", "script", "auto_time", "auto_time", "MiSTer community", "auto_time automatically detects your timezone and applies the correct date and time to your MiSTer."),
    ("cd_game_organizer", "scripts", "script", "cd_game_organizer", "CD Game Organizer", "MiSTer community", "cd_game_organizer organizes CD-based games into their own folders, helping keep virtual memory cards separated per game."),
    ("dav_browser", "scripts", "script", "dav_browser", "DAV Browser", "MiSTer community", "DAV Browser lets your MiSTer browse a WebDAV server, such as a NAS or remote file server, download ROMs or files, and optionally launch them after downloading."),
    ("ftp_save_sync", "scripts", "script", "ftp_save_sync", "FTP Save Sync", "Anime0t4ku", "ftp_save_sync automatically syncs your MiSTer saves to a remote FTP or SFTP server. It can also sync savestates and keep saves shared between multiple MiSTers."),
    ("static_wallpaper", "scripts", "script", "static_wallpaper", "Static Wallpaper", "Anime0t4ku", "static_wallpaper lets your MiSTer use a fixed menu wallpaper instead of the default changing wallpaper behavior."),
    ("syncthing", "scripts", "script", "syncthing", "Syncthing", "Syncthing", "Syncthing is a peer-to-peer file synchronization tool. On MiSTer, it can be used to sync folders such as saves or other files with your PC, NAS, or other devices."),
    ("ra_viewer", "scripts", "script", "ra_viewer", "RA Viewer", "MiSTer community", "RA Viewer shows your RetroAchievements progress directly on the MiSTer, including achievement information for your configured RetroAchievements account."),
    ("mms2_gb_core", "cores", "core", "mms2_gb_core", "MMS2 GB Core", "Heber", "Installs Heber’s custom GB core for MMS2 with physical cartridge support. The core is installed in a separate custom location and adds a MiSTer home screen shortcut for directly loading cartridges."),
    ("paprium_megadrive", "cores", "core", "paprium_megadrive", "Paprium MegaDrive", "Pezz82", "Installs Pezz82’s customized MegaDrive core for running Paprium. This only installs the core and launcher. Provide your own ROM and make sure you use the correct ROM version with WAV files."),
    ("megavgmdrive", "cores", "core", "megavgmdrive", "MegaVGMDrive", "dai-VGM", "Installs MegaVGMDrive, a MegaDrive/Genesis VGM playback core for MiSTer. This only installs the core, launcher, and game folder structure."),
    ("physical_disc_cores", "cores", "core", "physical_disc_cores", "Physical Disc Cores", "Anime0t4ku", "Adds experimental physical CD support to selected MiSTer cores using compatible external USB CD/DVD drives. This is a work in progress: compatibility and performance vary by drive, and PSX may stutter on many devices. Performance will improve over time, with more cores planned."),
    ("retroachievement_cores", "cores", "core", "retroachievement_cores", "RetroAchievement Cores", "MiSTer community", "RetroAchievement Cores adds RetroAchievements-enabled MiSTer cores and the required MiSTer_RA support files. It uses MGL launchers so your normal cores remain untouched."),
    ("3s_arm", "extras", "extra", "3s_arm", "3S-ARM", "MiSTer community", "3S-ARM is a MiSTer port/support package for Street Fighter III: Third Strike based on the PS2 version. It installs binaries/support files only, not game files."),
    ("sonic_mania_mister", "extras", "extra", "sonic_mania_mister", "Sonic Mania MiSTer", "MiSTer community", "Sonic Mania MiSTer lets your MiSTer run Sonic Mania using the MiSTer port, with support for the required Data.rsdk game file."),
    ("mister_quake", "extras", "extra", "mister_quake", "MiSTer Quake", "neofreno", "MiSTer Quake installs the Quake port for MiSTer. Provide your own PAK0.PAK and optional PAK1.PAK game data files."),
    ("mister_duke3d", "extras", "extra", "mister_duke3d", "MiSTer Duke3D", "neofreno", "MiSTer Duke3D installs the Duke Nukem 3D port for MiSTer. Provide your own DUKE3D.GRP game data file."),
    ("dreamster", "extras", "extra", "dreamster", "DreamSTer", "skmp", "DreamSTer is an emulation core that uses partial FPGA output to run Dreamcast software on MiSTer. It is currently in pre-release."),
    ("solarus", "extras", "extra", "solarus", "Solarus", "Solarus Team", "A port of the Solarus 2D action-RPG engine to MiSTer FPGA, supporting Zelda-like games such as The Legend of Zelda: Mystery of Solarus DX, Ocean's Heart, Yarntown, and many more."),
    ("mister_dvd", "extras", "extra", "mister_dvd", "MiSTer DVD", "owenb321", "An FPGA-based DVD-Video player core for MiSTer, built on MiSTer_MPEG2 and the MPEG2FPGA hardware decoder. Supports DVD menus, navigation, subtitles, and in-fabric audio/video decoding."),
    ("dvd_player", "extras", "extra", "dvd_player", "DVD-Player", "joedaniels198512-gif", "A hybrid DVD-Video core for MiSTer combining an FPGA companion core with ARM-side DVD playback and navigation. Supports physical DVDs and ISO images, authored menus, subtitles, audio switching, and PAL/NTSC output."),
    ("misterzine_frontend", "extras", "extra", "misterzine_frontend", "MiSTerZine Frontend", "Matija Erceg", "Browse MiSTer cores and arcade releases directly on your MiSTer, with release tracking, screenshots, installed/update status, and game launching."),
    ("zaparoo_frontend", "extras", "extra", "zaparoo_frontend", "Zaparoo Frontend", "Zaparoo Project", "Zaparoo Frontend provides a controller-friendly interface for browsing and launching content. It is installed as part of Zaparoo; uninstall it completely from the main Zaparoo entry."),
    ("ranny_snice_wallpapers", "wallpaper_packs", "wallpaper_pack", "ranny_snice_wallpapers", "Ranny Snice Wallpapers", "Ranny Snice", "A collection of MiSTer menu wallpapers by Ranny Snice, available in both 16:9 and 4:3 versions."),
    ("pcn_challenge_wallpapers", "wallpaper_packs", "wallpaper_pack", "pcn_challenge_wallpapers", "PCN Challenge Wallpapers", "Pixel Cherry Ninja", "Wallpapers created during PCN livestreams based on audience requests."),
    ("pcn_premium_wallpapers", "wallpaper_packs", "wallpaper_pack", "pcn_premium_wallpapers", "PCN Premium Member Wallpapers", "Pixel Cherry Ninja", "A wallpaper pack created for PCN Premium members on YouTube and Patreon."),
    ("anime0t4ku_wallpapers", "wallpaper_packs", "wallpaper_pack", "anime0t4ku_wallpapers", "Anime0t4ku Wallpapers", "Anime0t4ku", "A personal wallpaper pack by Anime0t4ku, made without fixed constraints."),
]

SCRIPT_STATUS_ATTRS = {
    "update_all": "update_all_installed",
    "zaparoo": "zaparoo_installed",
    "migrate_sd": "migrate_sd_installed",
    "cifs_mount": "cifs_installed",
    "auto_time": "auto_time_installed",
    "cd_game_organizer": "cd_game_organizer_installed",
    "dav_browser": "dav_browser_installed",
    "ftp_save_sync": "ftp_save_sync_installed",
    "static_wallpaper": "static_wallpaper_installed",
}

SCRIPT_INSTALLERS = {
    "update_all": (install_update_all, install_update_all_local, uninstall_update_all, uninstall_update_all_local),
    "misterfin": (install_or_update_misterfin, install_or_update_misterfin_local, uninstall_misterfin, uninstall_misterfin_local),
    "mister_monitor": (install_or_update_mister_monitor, install_or_update_mister_monitor_local, uninstall_mister_monitor, uninstall_mister_monitor_local),
    "user_profiles": (install_or_update_user_profiles, install_or_update_user_profiles_local, uninstall_user_profiles, uninstall_user_profiles_local),
    "collection_launcher": (install_or_update_collection_launcher, install_or_update_collection_launcher_local, uninstall_collection_launcher, uninstall_collection_launcher_local),
    "mister_hifi": (install_or_update_mister_hifi, install_or_update_mister_hifi_local, uninstall_mister_hifi, uninstall_mister_hifi_local),
    "disc_tools": (install_or_update_disc_tools, install_or_update_disc_tools_local, uninstall_disc_tools, uninstall_disc_tools_local),
    "zaparoo": (install_zaparoo, install_zaparoo_local, uninstall_zaparoo, uninstall_zaparoo_local),
    "migrate_sd": (install_migrate_sd, install_migrate_sd_local, uninstall_migrate_sd, uninstall_migrate_sd_local),
    "cifs_mount": (install_cifs_mount, install_cifs_mount_local, uninstall_cifs_mount, uninstall_cifs_mount_local),
    "auto_time": (install_auto_time, install_auto_time_local, uninstall_auto_time, uninstall_auto_time_local),
    "cd_game_organizer": (install_cd_game_organizer, install_cd_game_organizer_local, uninstall_cd_game_organizer, uninstall_cd_game_organizer_local),
    "dav_browser": (install_dav_browser, install_dav_browser_local, uninstall_dav_browser, uninstall_dav_browser_local),
    "ftp_save_sync": (install_ftp_save_sync, install_ftp_save_sync_local, uninstall_ftp_save_sync, uninstall_ftp_save_sync_local),
    "static_wallpaper": (install_static_wallpaper, install_static_wallpaper_local, uninstall_static_wallpaper, uninstall_static_wallpaper_local),
    "syncthing": (install_syncthing, install_syncthing_local, uninstall_syncthing, uninstall_syncthing_local),
    "ra_viewer": (install_ra_viewer, install_ra_viewer_local, uninstall_ra_viewer, uninstall_ra_viewer_local),
}

EXTRA_HANDLERS = {
    "mister_emby": (get_misteremby_status, get_misteremby_status, install_or_update_misteremby, install_or_update_misteremby_local, uninstall_misteremby, uninstall_misteremby_local),
    "3s_arm": (get_3sx_status, get_3sx_status_local, install_or_update_3sx, install_or_update_3sx_local, uninstall_3sx, uninstall_3sx_local),
    "3sx_mister": (get_3sx_status, get_3sx_status_local, install_or_update_3sx, install_or_update_3sx_local, uninstall_3sx, uninstall_3sx_local),
    "sonic_mania_mister": (get_sonic_mania_status, get_sonic_mania_status_local, install_or_update_sonic_mania, install_or_update_sonic_mania_local, uninstall_sonic_mania, uninstall_sonic_mania_local),
    "mister_quake": (get_mister_quake_status, get_mister_quake_status_local, install_or_update_mister_quake, install_or_update_mister_quake_local, uninstall_mister_quake, uninstall_mister_quake_local),
    "mister_duke3d": (get_mister_duke3d_status, get_mister_duke3d_status_local, install_or_update_mister_duke3d, install_or_update_mister_duke3d_local, uninstall_mister_duke3d, uninstall_mister_duke3d_local),
    "dreamster": (get_dreamster_status, get_dreamster_status_local, install_or_update_dreamster, install_or_update_dreamster_local, uninstall_dreamster, uninstall_dreamster_local),
    "zaparoo_frontend": (get_zaparoo_launcher_status, get_zaparoo_launcher_status_local, install_or_update_zaparoo_launcher, install_or_update_zaparoo_launcher_local, uninstall_zaparoo_launcher, uninstall_zaparoo_launcher_local),
    "mms2_gb_core": (get_mms2_gb_core_status, get_mms2_gb_core_status_local, install_or_update_mms2_gb_core, install_or_update_mms2_gb_core_local, uninstall_mms2_gb_core, uninstall_mms2_gb_core_local),
    "paprium_megadrive": (get_paprium_megadrive_status, get_paprium_megadrive_status_local, install_or_update_paprium_megadrive, install_or_update_paprium_megadrive_local, uninstall_paprium_megadrive, uninstall_paprium_megadrive_local),
    "megavgmdrive": (get_megavgmdrive_status, get_megavgmdrive_status_local, install_or_update_megavgmdrive, install_or_update_megavgmdrive_local, uninstall_megavgmdrive, uninstall_megavgmdrive_local),
    "physical_disc_cores": (get_physical_disc_status, get_physical_disc_status_local, install_or_update_physical_disc, install_or_update_physical_disc_local, uninstall_physical_disc, uninstall_physical_disc_local),
    "retroachievement_cores": (get_ra_cores_status, get_ra_cores_status_local, install_or_update_ra_cores, install_or_update_ra_cores_local, uninstall_ra_cores, uninstall_ra_cores_local),
    "solarus": (get_solarus_status, get_solarus_status_local, install_or_update_solarus, install_or_update_solarus_local, uninstall_solarus, uninstall_solarus_local),
    "mister_dvd": (get_mister_dvd_status, get_mister_dvd_status_local, install_or_update_mister_dvd, install_or_update_mister_dvd_local, uninstall_mister_dvd, uninstall_mister_dvd_local),
    "dvd_player": (get_dvd_player_status, get_dvd_player_status_local, install_or_update_dvd_player, install_or_update_dvd_player_local, uninstall_dvd_player, uninstall_dvd_player_local),
    "misterzine_frontend": (get_misterzine_frontend_status, get_misterzine_frontend_status_local, install_or_update_misterzine_frontend, install_or_update_misterzine_frontend_local, uninstall_misterzine_frontend, uninstall_misterzine_frontend_local),
}

@dataclass
class InstallCenterContext:
    mode: str
    connection: object = None
    sd_root: str = ""

    @property
    def offline(self) -> bool:
        return self.mode == "offline"

    @property
    def online(self) -> bool:
        return not self.offline


def fallback_catalog() -> dict:
    return {
        "schema_version": 1,
        "catalog_version": "bundled",
        "name": "MiSTer Companion Hub",
        "updated": "bundled",
        "minimum_app_version": "6.0.0",
        "categories": CATEGORY_FALLBACK,
        "items": [
            {
                "schema_version": 1,
                "id": item_id,
                "category": category,
                "type": item_type,
                "handler": handler,
                "name": name,
                "author": author,
                "date_added": "2026-06-23T00:00:00Z",
                "description": description,
                "visibility": "public",
                "sort_order": index * 10,
            }
            for index, (item_id, category, item_type, handler, name, author, description) in enumerate(FALLBACK_ITEMS, start=1)
        ],
    }


def load_catalog() -> dict:
    return normalize_catalog(hub.load_catalog())


def normalize_catalog(catalog: dict) -> dict:
    if not isinstance(catalog, dict):
        raise ValueError("Catalog is not a JSON object.")

    categories = catalog.get("categories") or CATEGORY_FALLBACK
    items = catalog.get("items") or []
    category_default_thumbnails = {
        cat.get("id"): cat.get("default_thumbnail")
        for cat in categories
        if isinstance(cat, dict)
    }

    normalized_items = []
    for index, item in enumerate(items):
        if not isinstance(item, dict):
            continue
        if item.get("visibility") == "template":
            continue
        if not item.get("id") or not item.get("name"):
            continue
        normalized = dict(item)
        normalized.setdefault("sort_order", index * 10)
        normalized.setdefault("version", None)
        normalized.setdefault("release_date", None)
        normalized.setdefault("description", "")
        normalized.setdefault("category", "extras")
        normalized.setdefault("type", normalized.get("category", "extra"))
        normalized.setdefault("handler", normalized.get("id"))
        if not normalized.get("resolved_thumbnail"):
            normalized["resolved_thumbnail"] = normalized.get("thumbnail") or category_default_thumbnails.get(normalized.get("category"))
        normalized_items.append(normalized)

    category_ids_with_items = {item.get("category") for item in normalized_items}
    normalized_categories = []
    for cat in categories:
        if not isinstance(cat, dict):
            continue
        if cat.get("hide_when_empty") and cat.get("id") not in category_ids_with_items:
            continue
        normalized_categories.append(dict(cat))

    catalog = dict(catalog)
    catalog["categories"] = sorted(normalized_categories, key=lambda c: c.get("sort_order", 999))
    catalog["items"] = sorted(normalized_items, key=lambda i: (i.get("category", ""), i.get("sort_order", 999), i.get("name", "")))
    return catalog


def build_context(main_window) -> InstallCenterContext:
    offline = hasattr(main_window, "is_offline_mode") and main_window.is_offline_mode()
    if offline:
        sd_root = main_window.get_offline_sd_root() if hasattr(main_window, "get_offline_sd_root") else ""
        return InstallCenterContext(mode="offline", connection=main_window.connection, sd_root=sd_root)
    return InstallCenterContext(mode="online", connection=main_window.connection, sd_root="")


def context_ready(context: InstallCenterContext) -> tuple[bool, str]:
    if context.offline:
        if not context.sd_root:
            return False, "Needs SD card"
        return True, "Ready"
    if not context.connection or not context.connection.is_connected():
        return False, "Needs connection"
    return True, "Ready"


def _script_status_text(handler: str, scripts_status, syncthing_status=None, ra_viewer_status=None) -> dict:
    if handler == "syncthing":
        if isinstance(syncthing_status, dict):
            result = _status_from_text(syncthing_status.get("status_text", "Status unknown"), bool(syncthing_status.get("installed", False)), False)
            result.update({k: syncthing_status.get(k) for k in (
                "install_enabled", "boot_label", "boot_enabled", "uninstall_enabled",
                "running", "start_on_boot_enabled"
            )})
            return result
        return {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}

    if handler == "ra_viewer":
        if isinstance(ra_viewer_status, dict):
            result = _status_from_text(ra_viewer_status.get("status_text", "Status unknown"), bool(ra_viewer_status.get("installed", False)), False)
            result.update({k: ra_viewer_status.get(k) for k in (
                "install_enabled", "edit_config_enabled", "uninstall_enabled"
            )})
            return result
        return {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}

    attr = SCRIPT_STATUS_ATTRS.get(handler)
    installed = bool(getattr(scripts_status, attr, False)) if attr else False

    if not installed:
        return {"state": "not_installed", "status_text": "Not installed", "installed": False, "update_available": False}

    if handler == "zaparoo":
        # Zaparoo has a real version command, so it is handled separately in
        # check_item_status/check_all_status where the online/offline context is available.
        if not getattr(scripts_status, "zaparoo_installed", False):
            return {"state": "not_installed", "status_text": "Not installed", "installed": False, "update_available": False}
        if not getattr(scripts_status, "zaparoo_service_enabled", False):
            return {"state": "installed", "status_text": "Installed, service disabled", "installed": True, "update_available": False}
        return {"state": "installed", "status_text": "Installed", "installed": True, "update_available": False}

    if handler == "cifs_mount":
        missing_required_files = []
        if not getattr(scripts_status, "cifs_umount_installed", False):
            missing_required_files.append("cifs_umount.sh")

        if missing_required_files:
            return {
                "state": "update_available",
                "status_text": f"Update available, missing {', '.join(missing_required_files)}",
                "installed": True,
                "update_available": True,
                "install_label": "Update",
                "install_enabled": True,
            }
        if not getattr(scripts_status, "cifs_configured", False):
            return {"state": "installed", "status_text": "Installed, not configured", "installed": True, "update_available": False}
        return {"state": "installed", "status_text": "Configured", "installed": True, "update_available": False}

    if handler == "dav_browser":
        if not getattr(scripts_status, "dav_browser_configured", False):
            return {"state": "installed", "status_text": "Installed, not configured", "installed": True, "update_available": False}
        return {"state": "installed", "status_text": "Configured", "installed": True, "update_available": False}

    if handler == "ftp_save_sync":
        if not getattr(scripts_status, "ftp_save_sync_configured", False):
            return {"state": "installed", "status_text": "Installed, not configured", "installed": True, "update_available": False}
        if getattr(scripts_status, "ftp_save_sync_service_enabled", False):
            return {"state": "installed", "status_text": "Configured, service enabled", "installed": True, "update_available": False}
        return {"state": "installed", "status_text": "Configured, service disabled", "installed": True, "update_available": False}

    if handler == "static_wallpaper":
        if getattr(scripts_status, "static_wallpaper_active", False):
            return {"state": "installed", "status_text": "Installed, wallpaper active", "installed": True, "update_available": False}
        if getattr(scripts_status, "static_wallpaper_saved", False):
            return {"state": "installed", "status_text": "Installed, selection saved", "installed": True, "update_available": False}

    return {"state": "installed", "status_text": "Installed", "installed": True, "update_available": False}


def _status_from_text(text: str, installed=False, update_available=False) -> dict:
    lowered = str(text or "").lower()
    state = "unknown"
    if update_available or "update" in lowered:
        state = "update_available"
    elif "not installed" in lowered:
        state = "not_installed"
    elif installed or "installed" in lowered or "configured" in lowered:
        state = "installed"
    return {"state": state, "status_text": text or "Status unknown", "installed": state in {"installed", "update_available"}, "update_available": update_available or state == "update_available"}


def _extra_status(handler: str, context: InstallCenterContext, check_latest: bool, log=None) -> dict:
    functions = EXTRA_HANDLERS.get(handler)
    if not functions:
        return {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}

    get_online, get_local = functions[0], functions[1]
    if context.offline:
        if handler == "retroachievement_cores":
            status = get_local(context.sd_root, check_latest=check_latest, log=log)
        else:
            status = get_local(context.sd_root, check_latest=check_latest)
    else:
        if handler == "retroachievement_cores":
            status = get_online(context.connection, check_latest=check_latest, log=log)
        else:
            status = get_online(context.connection, check_latest=check_latest)

    if not isinstance(status, dict):
        return {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}

    installed = bool(status.get("installed"))
    update_available = bool(status.get("update_available"))
    text = status.get("status_text") or ("Update available" if update_available else "Installed" if installed else "Not installed")
    result = _status_from_text(text, installed=installed, update_available=update_available)
    result["installed_version"] = status.get("installed_version")
    result["latest_version"] = status.get("latest_version")
    for key in (
        "install_label", "install_enabled", "uninstall_enabled", "upload_enabled",
        "folder_open_enabled", "edit_config_enabled", "disable_enabled", "installed", "update_available", "repair_action",
        "components", "installed_component_keys", "incomplete_component_keys",
        "missing_component_keys", "all_components_installed", "outdated_sources",
        "auto_disc_detection_enabled", "auto_disc_detection_current_main",
        "ini_migration_required", "frontend_enabled", "toggle_enabled", "libdvdcss_present"
    ):
        if key in status:
            result[key] = status.get(key)
    return result


def update_check_result_text(status: dict) -> str:
    status = status or {}
    status_text = str(status.get("status_text") or "")
    if status.get("latest_error") or "update check failed" in status_text.lower() or status.get("state") == "unknown":
        return "Update check failed."
    if status.get("manual_install"):
        return "Manual install found."
    if status.get("update_available"):
        return "Update available."
    if status.get("installed"):
        return "No updates available."
    if "not installed" in status_text.lower():
        return "Not installed."
    return status_text or "Update status unavailable."


def _apply_downloader_managed_status(
    handler: str,
    context: InstallCenterContext,
    status: dict,
    *,
    check_latest: bool = False,
    presence_state: dict | None = None,
    item: dict | None = None,
) -> dict:
    """Apply one consistent file/registration status to a Downloader-backed item."""
    db_id = database_id(item) if item else DOWNLOADER_HANDLER_DATABASES.get(handler)
    if not db_id:
        return dict(status or {})

    presence = presence_state
    backends = {db_id: database_recipe(item)} if item and database_recipe(item) else {}
    if presence is None:
        presence = (
            _cheap_downloader_presence_local(context.sd_root, [db_id], backends=backends)
            if context.offline
            else _cheap_downloader_presence_online(context.connection, [db_id], backends=backends)
        ).get(db_id) or {}
    if not presence.get("recognized"):
        if item and hub.generic_new(item):
            return _unavailable_status("Status unknown")
        return dict(status or {})

    files_present = bool(presence.get("installed"))
    registered = (
        database_registered_local(context.sd_root, db_id)
        if context.offline
        else database_registered_online(context.connection, db_id)
    )
    result = dict(status or {})
    result["installed"] = files_present
    result["update_available"] = False
    result["manual_install"] = bool(files_present and not registered)

    if result["manual_install"]:
        result.update({
            "state": "manual_install",
            "status_text": "Manual install found",
            "install_label": "Migrate / Update",
            "install_enabled": True,
            "uninstall_enabled": False,
            "repair_action": False,
        })
        return result

    if not files_present:
        result.update({
            "state": "not_installed",
            "status_text": "Not installed",
            "install_label": "Install",
            "install_enabled": True,
            "uninstall_enabled": False,
        })
        return result

    result["state"] = "installed"
    result.setdefault("uninstall_enabled", True)
    if item and hub.declarative(item, "downloader"):
        result = recipes.apply_ini_status(item, context, result)
    if result.get("repair_action"):
        return result
    if result.get("ini_migration_required"):
        result.update(state="update_available",status_text="Update available",update_available=True,install_label="Update",install_enabled=True)
        return result

    update_available = False
    if check_latest:
        states = (
            inspect_named_databases_local(context.sd_root, [db_id], log=None)
            if context.offline
            else inspect_named_databases_online(context.connection, [db_id], log=None)
        )
        update_available = bool((states.get(db_id) or {}).get("update_available"))
    result.update({
        "state": "update_available" if update_available else "installed",
        "status_text": "Update available" if update_available else "Installed",
        "update_available": update_available,
        "install_label": "Update" if update_available else "Installed",
        "install_enabled": update_available,
    })
    return result


def check_item_status(item: dict, context: InstallCenterContext, check_latest: bool = False, log=None) -> dict:
    ready, reason = context_ready(context)
    if not ready:
        return {"state": reason.lower().replace(" ", "_"), "status_text": reason, "installed": False, "update_available": False}

    item_id = item.get("id")
    handler = item.get("handler") or item_id
    item_type = item.get("type") or item.get("category")
    category = item.get("category")

    if not _mode_allowed(item, context):
        return _unavailable_status("Not available in this mode")
    if hub.declarative(item):
        kind = item["backend"]["kind"]
        if kind in {"file", "script", "archive"}:
            return recipes.check_file_status(item, context, check_latest, log)
        if kind == "downloader":
            base = _extra_status(handler, context, False, log=log) if handler in EXTRA_HANDLERS else {}
            return _apply_downloader_managed_status(handler, context, base, check_latest=check_latest, item=item)
        if kind == "rom":
            return check_rom_status(item, context)
        if kind == "wallpaper_pack":
            return check_wallpaper_status(item, context)

    if item_type == "script" or category == "scripts":
        if handler in DOWNLOADER_HANDLER_DATABASES:
            return _apply_downloader_managed_status(
                handler, context, {}, check_latest=check_latest, item=item
            )
        scripts_status = get_scripts_status_local(context.sd_root) if context.offline else get_scripts_status(context.connection)
        if handler == "zaparoo":
            try:
                return get_zaparoo_update_status_local(context.sd_root, check_latest=check_latest, log=log) if context.offline else get_zaparoo_update_status(context.connection, check_latest=check_latest, log=log)
            except Exception as e:
                return {"state": "unknown", "status_text": f"Status unknown ({e})", "installed": False, "update_available": False}
        syncthing_status = None
        ra_viewer_status = None
        if handler == "syncthing":
            try:
                syncthing_status = get_syncthing_status_local(context.sd_root) if context.offline else get_syncthing_status(context.connection)
            except Exception as e:
                syncthing_status = {"status_text": f"Status unknown ({e})"}
        if handler == "ra_viewer":
            try:
                ra_viewer_status = get_ra_viewer_status_local(context.sd_root) if context.offline else get_ra_viewer_status(context.connection)
            except Exception as e:
                ra_viewer_status = {"status_text": f"Status unknown ({e})"}
        base_status = _script_status_text(handler, scripts_status, syncthing_status, ra_viewer_status)
        if handler == "cifs_mount":
            return get_cifs_update_status(
                base_status,
                check_latest=check_latest,
                connection=context.connection,
                sd_root=context.sd_root,
                offline=context.offline,
                log=log,
            )
        return apply_script_update_status(
            handler,
            base_status,
            check_latest=check_latest,
            connection=context.connection,
            sd_root=context.sd_root,
            offline=context.offline,
            log=log,
        )
    if item_type in {"extra", "core"} or category in {"extras", "cores"}:
        status = _extra_status(
            handler,
            context,
            check_latest and handler not in DOWNLOADER_HANDLER_DATABASES and handler not in UPDATE_CHECK_EXCLUDED_HANDLERS,
            log=log,
        )
        if handler in DOWNLOADER_HANDLER_DATABASES:
            status = _apply_downloader_managed_status(
                handler, context, status, check_latest=check_latest, item=item
            )
        return status
    if item_type == "rom" or category == "roms":
        return check_rom_status(item, context)
    if item_type == "wallpaper_pack" or category == "wallpaper_packs":
        return check_wallpaper_status(item, context)
    return {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}

def check_all_status(catalog: dict, context: InstallCenterContext, check_latest: bool = False, log=None) -> dict:
    ready, reason = context_ready(context)
    results = {}

    if not ready:
        for item in catalog.get("items", []):
            results[item.get("id")] = {"state": reason.lower().replace(" ", "_"), "status_text": reason, "installed": False, "update_available": False}
        return results

    scripts_status = None
    syncthing_status = None
    ra_viewer_status = None
    downloader_install_states = {}

    downloader_db_ids = list(dict.fromkeys(database_id(item) for item in catalog.get("items", [])
                                            if database_id(item) and _mode_allowed(item, context)))
    database_backends = {database_id(item): database_recipe(item) for item in catalog.get("items", [])
                         if database_id(item) and database_recipe(item)}

    has_script_items = any(
        item.get("type") == "script" or item.get("category") == "scripts"
        for item in catalog.get("items", [])
    )

    def scan_downloader_install_states():
        if not downloader_db_ids:
            return {}
        return (
            _cheap_downloader_presence_local(context.sd_root, downloader_db_ids, backends=database_backends)
            if context.offline
            else _cheap_downloader_presence_online(context.connection, downloader_db_ids, backends=database_backends)
        )

    def scan_scripts_status():
        if not has_script_items:
            return None
        return get_scripts_status_local(context.sd_root) if context.offline else get_scripts_status(context.connection)

    def scan_syncthing_status():
        if not has_script_items:
            return None
        return get_syncthing_status_local(context.sd_root) if context.offline else get_syncthing_status(context.connection)

    def scan_ra_viewer_status():
        if not has_script_items:
            return None
        return get_ra_viewer_status_local(context.sd_root) if context.offline else get_ra_viewer_status(context.connection)

    if has_script_items and log:
        log("Scanning installed scripts once for all script entries...\n")

    jobs = {}
    with ThreadPoolExecutor(max_workers=4) as executor:
        if downloader_db_ids:
            jobs["downloader"] = executor.submit(scan_downloader_install_states)
        if has_script_items:
            jobs["scripts"] = executor.submit(scan_scripts_status)
            jobs["syncthing"] = executor.submit(scan_syncthing_status)
            jobs["ra_viewer"] = executor.submit(scan_ra_viewer_status)

        if "downloader" in jobs:
            try:
                downloader_install_states = jobs["downloader"].result()
            except Exception:
                downloader_install_states = {}
        if "scripts" in jobs:
            try:
                scripts_status = jobs["scripts"].result()
            except Exception:
                scripts_status = None
        if "syncthing" in jobs:
            try:
                syncthing_status = jobs["syncthing"].result()
            except Exception as e:
                syncthing_status = {"status_text": f"Status unknown ({e})"}
        if "ra_viewer" in jobs:
            try:
                ra_viewer_status = jobs["ra_viewer"].result()
            except Exception as e:
                ra_viewer_status = {"status_text": f"Status unknown ({e})"}

    registration_cache = (
        cache_database_registration_local(context.sd_root)
        if context.offline
        else cache_database_registration_online(context.connection)
    )
    with registration_cache:
        for item in catalog.get("items", []):
            item_id = item.get("id")
            handler = item.get("handler") or item_id
            item_type = item.get("type") or item.get("category")
            category = item.get("category")
            db_id = database_id(item)
            if not _mode_allowed(item, context):
                results[item_id] = _unavailable_status("Not available in this mode")
                continue

            try:
                item_name = item.get("name") or item_id or "item"
                if log and not (check_latest and handler in UPDATE_CHECK_EXCLUDED_HANDLERS):
                    log(f"Checking {item_name}...\n")
                item_check_latest = bool(
                    check_latest
                    and not db_id
                    and handler not in UPDATE_CHECK_EXCLUDED_HANDLERS
                )
                if hub.declarative(item) and item["backend"]["kind"] in {"file", "script", "archive"}:
                    results[item_id] = recipes.check_file_status(item, context, item_check_latest, log)
                elif hub.declarative(item, "downloader") and hub.generic_new(item):
                    results[item_id] = {}
                elif item_type == "script" or category == "scripts":
                    if handler == "zaparoo":
                        results[item_id] = get_zaparoo_update_status_local(context.sd_root, check_latest=item_check_latest, log=log) if context.offline else get_zaparoo_update_status(context.connection, check_latest=item_check_latest, log=log)
                    else:
                        base_status = _script_status_text(handler, scripts_status, syncthing_status, ra_viewer_status)
                        if handler == "cifs_mount":
                            results[item_id] = get_cifs_update_status(
                                base_status,
                                check_latest=item_check_latest,
                                connection=context.connection,
                                sd_root=context.sd_root,
                                offline=context.offline,
                                log=log,
                            )
                        else:
                            results[item_id] = apply_script_update_status(
                                handler,
                                base_status,
                                check_latest=item_check_latest,
                                connection=context.connection,
                                sd_root=context.sd_root,
                                offline=context.offline,
                                log=log,
                            )
                elif item_type in {"extra", "core"} or category in {"extras", "cores"}:
                    results[item_id] = _extra_status(handler, context, item_check_latest, log=log)
                elif item_type == "rom" or category == "roms":
                    results[item_id] = check_rom_status(item, context)
                elif item_type == "wallpaper_pack" or category == "wallpaper_packs":
                    results[item_id] = check_wallpaper_status(item, context)
                else:
                    results[item_id] = {"state": "unknown", "status_text": "Status unknown", "installed": False, "update_available": False}
            except Exception as e:
                results[item_id] = {"state": "unknown", "status_text": f"Status unknown ({e})", "installed": False, "update_available": False}

            status = dict(results.get(item_id) or {})
            if db_id:
                try:
                    results[item_id] = _apply_downloader_managed_status(
                        handler, context, status, check_latest=False,
                        presence_state=downloader_install_states.get(db_id, {"recognized": False}),
                        item=item,
                    )
                except Exception as e:
                    results[item_id] = _unavailable_status(f"Status unknown ({e})")

            if (
                check_latest
                and log
                and not db_id
                and handler not in UPDATE_CHECK_EXCLUDED_HANDLERS
            ):
                log(update_check_result_text(results[item_id]) + "\n")

    if check_latest:
        downloader_items = []
        for item in catalog.get("items", []):
            item_id = item.get("id")
            handler = item.get("handler") or item_id
            db_id = database_id(item)
            status = results.get(item_id) or {}
            if db_id and status.get("installed") and not status.get("repair_action") and not status.get("manual_install"):
                downloader_items.append((item, db_id))

        if downloader_items:
            db_ids = list(dict.fromkeys(db_id for _item, db_id in downloader_items))
            for db_id in db_ids:
                item_for_db = next(item for item, id_ in downloader_items if id_ == db_id)
                _adopt_downloader_database_if_missing(context, db_id, item_for_db)
            if log:
                log(f"Checking {len(db_ids)} Downloader database(s) together...\n")
            checks = check_named_databases_local(context.sd_root, db_ids, log=None) if context.offline else check_named_databases_online(context.connection, db_ids, log=None)
            for item, db_id in downloader_items:
                item_id = item.get("id")
                status = dict(results.get(item_id) or {})
                available = bool(checks.get(db_id)) or bool(status.get("ini_migration_required"))
                status.update({
                    "state": "update_available" if available else "installed",
                    "status_text": "Update available" if available else "Installed",
                    "update_available": available,
                    "install_label": "Update" if available else "Installed",
                    "install_enabled": available,
                })
                results[item_id] = status
                if log:
                    log(f"{item.get('name') or item_id}: {update_check_result_text(status)}\n")

    return results


def _local_manifest_path(sd_root: str) -> Path:
    root = Path(sd_root).expanduser().resolve()
    return root / "Scripts" / ".config" / "mister_companion" / "install_center" / "installed_roms.json"




def _wallpaper_handler_id(item_or_handler) -> str:
    if isinstance(item_or_handler, dict):
        handler = item_or_handler.get("handler") or item_or_handler.get("id")
        item_id = item_or_handler.get("id") or handler
    else:
        handler = item_or_handler
        item_id = handler
    if handler == "wallpaper_pack":
        return item_id
    return handler


def _wallpaper_fetch_items(handler, variant: str | None = None):
    if isinstance(handler, dict) and hub.declarative(handler, "wallpaper_pack"):
        spec = handler["backend"]["wallpaper"]
        wallpapers = _fetch_db_items(spec["database_url"], raw_base=spec["raw_base"])
        validated = []
        for wallpaper in wallpapers:
            try:
                name = hub.safe_relative(wallpaper["name"])
                if "/" in name:
                    continue
                hub.safe_url(wallpaper["download_url"])
                validated.append(wallpaper)
            except (KeyError, ValueError):
                continue
        wallpapers = validated
        if spec["variants"]:
            a, b = [], []
            for item in wallpapers:
                (b if any(token in item.get("name", "").lower() for token in spec["variant_43_tokens"]) else a).append(item)
            return a if variant == "169" else b if variant == "43" else a + b
        return wallpapers
    handler = _wallpaper_handler_id(handler)
    if handler == "ranny_snice_wallpapers":
        wallpapers_169, wallpapers_43 = fetch_ranny_wallpapers()
        if variant == "169":
            return wallpapers_169
        if variant == "43":
            return wallpapers_43
        return wallpapers_169 + wallpapers_43
    if handler == "pcn_challenge_wallpapers":
        return fetch_pcn_wallpapers()
    if handler == "pcn_premium_wallpapers":
        return fetch_pcn_premium_wallpapers()
    if handler == "anime0t4ku_wallpapers":
        return fetch_ot4ku_wallpapers()
    return []


def check_wallpaper_status(item: dict, context: InstallCenterContext) -> dict:
    handler = _wallpaper_handler_id(item)
    installed_files = get_installed_wallpapers_local(context.sd_root) if context.offline else get_installed_wallpapers(context.connection)

    if hub.wallpaper_variants(item):
        if hub.declarative(item, "wallpaper_pack"):
            wallpapers = _wallpaper_fetch_items(item)
            tokens = item["backend"]["wallpaper"]["variant_43_tokens"]
            wallpapers_43 = [w for w in wallpapers if any(t in w.get("name","").lower() for t in tokens)]
            wallpapers_169 = [w for w in wallpapers if w not in wallpapers_43]
        else:
            wallpapers_169, wallpapers_43 = fetch_ranny_wallpapers()
        installed_169, missing_169 = build_install_state(wallpapers_169, installed_files)
        installed_43, missing_43 = build_install_state(wallpapers_43, installed_files)
        installed = bool(installed_169 or installed_43)
        update_available = bool((installed_169 and missing_169) or (installed_43 and missing_43))
        result = {
            "ranny_169_installed": bool(installed_169),
            "ranny_169_missing": bool(missing_169),
            "ranny_43_installed": bool(installed_43),
            "ranny_43_missing": bool(missing_43),
        }
    else:
        wallpapers = _wallpaper_fetch_items(item)
        installed, missing = build_install_state(wallpapers, installed_files)
        installed = bool(installed)
        update_available = bool(installed and missing)
        result = {
            "wallpaper_installed": bool(installed),
            "wallpaper_missing": bool(missing),
        }

    result.update({
        "state": "update_available" if update_available else "installed" if installed else "not_installed",
        "status_text": "Update available" if update_available else "Installed" if installed else "Not installed",
        "installed": installed,
        "update_available": update_available,
    })
    try:
        result["folder_available"] = True if context.offline else wallpaper_folder_exists(context.connection)
    except Exception:
        result["folder_available"] = False
    return result


def install_wallpaper_pack(item: dict, context: InstallCenterContext, log: Callable[[str], None], variant: str | None = None):
    if not _mode_allowed(item, context):
        raise RuntimeError("Not available in this mode")
    handler = _wallpaper_handler_id(item)
    wallpapers = _wallpaper_fetch_items(item, variant=variant)
    if not wallpapers:
        log("No wallpapers found.\n")
        return
    if context.offline:
        count = install_wallpaper_items_local(context.sd_root, wallpapers, log)
    else:
        count = install_wallpaper_items(context.connection, wallpapers, log)
    log(f"\nFinished. {count} wallpapers installed.\n")


def uninstall_wallpaper_pack(item: dict, context: InstallCenterContext, log: Callable[[str], None]):
    wallpapers = _wallpaper_fetch_items(item)
    if context.offline:
        removed = remove_installed_wallpapers_local(context.sd_root, wallpapers, log)
    else:
        removed = remove_installed_wallpapers(context.connection, wallpapers, log)
    log(f"\nFinished. {removed} wallpapers removed.\n")


def open_wallpaper_folder(context: InstallCenterContext):
    if context.offline:
        open_wallpaper_folder_local(context.sd_root)
    else:
        open_wallpaper_folder_on_host(
            context.connection.host,
            context.connection.username or "root",
            context.connection.password or "1",
        )


def _rom_manifest_path_for_context(context: InstallCenterContext):
    if context.offline:
        return _local_manifest_path(context.sd_root)
    return ROM_MANIFEST_REMOTE_PATH


def _empty_rom_manifest():
    return {"schema_version": 1, "installed_roms": {}}


def _read_rom_manifest(context: InstallCenterContext) -> dict:
    try:
        if context.offline:
            path = _local_manifest_path(context.sd_root)
            if path.exists():
                data = json.loads(path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    data.setdefault("installed_roms", {})
                    return data
        else:
            raw = context.connection.run_command(f"cat {ROM_MANIFEST_REMOTE_PATH} 2>/dev/null")
            if raw:
                data = json.loads(raw)
                if isinstance(data, dict):
                    data.setdefault("installed_roms", {})
                    return data
    except Exception:
        pass
    return _empty_rom_manifest()


def _write_rom_manifest(context: InstallCenterContext, manifest: dict):
    manifest.setdefault("schema_version", 1)
    manifest.setdefault("installed_roms", {})
    text = json.dumps(manifest, indent=2, ensure_ascii=False)
    if context.offline:
        path = _local_manifest_path(context.sd_root)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return

    sftp = context.connection.client.open_sftp()
    try:
        ensure_remote_dir(sftp, "/media/fat/Scripts/.config/mister_companion/install_center")
        with sftp.open(ROM_MANIFEST_REMOTE_PATH, "w") as handle:
            handle.write(text)
    finally:
        sftp.close()


def normalize_mister_relative_path(path: str, default="/games") -> str:
    text = str(path or default).replace("\\", "/").strip()
    if not text:
        text = default
    if text.startswith("/media/fat"):
        text = text[len("/media/fat"):]
    elif re.match(r"^/media/usb\d+(?:/|$)", text):
        text = normalize_remote_path(text)
        return text if text != "/" else default
    if not text.startswith("/"):
        text = "/" + text
    text = normalize_remote_path(text)
    if text == "/":
        text = default
    return text


def resolve_mister_relative_path(context: InstallCenterContext, relative_path: str) -> str:
    relative_path = normalize_mister_relative_path(relative_path)
    if context.offline:
        return str(Path(context.sd_root).expanduser().resolve() / relative_path.strip("/"))
    if re.match(r"^/media/usb\d+(?:/|$)", relative_path):
        return relative_path
    return "/media/fat" + relative_path


def _download_rom_file(url: str, log: Callable[[str], None]) -> bytes:
    if not url:
        raise RuntimeError("This ROM entry does not have a download URL.")
    log(f"Downloading {url}...\n")
    return hub.download_bytes(url, limit=recipes.MAX_PAYLOAD, timeout=60)


def _rom_install_extensions(item: dict):
    download = item.get("download") or {}
    extensions = download.get("install_extensions") or []
    if isinstance(extensions, str):
        extensions = [extensions]
    return {str(ext).lower() for ext in extensions if str(ext).startswith(".")}


def _rom_download_filename(item: dict, url: str) -> str:
    name = str((item.get("download") or {}).get("filename") or "").strip()
    if not name:
        name = Path(str(url).split("?", 1)[0]).name
    if not name:
        name = f"{item.get('id', 'rom')}.rom"
    hub.safe_relative(name)
    if "/" in name:
        raise ValueError("Invalid ROM download filename")
    return name


def _write_rom_file(context: InstallCenterContext, target_relative: str, data: bytes, log: Callable[[str], None]):
    target_relative = normalize_mister_relative_path(target_relative)
    if context.offline:
        target = Path(resolve_mister_relative_path(context, target_relative))
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    else:
        target = resolve_mister_relative_path(context, target_relative)
        sftp = context.connection.client.open_sftp()
        try:
            ensure_remote_dir(sftp, str(Path(target).parent).replace("\\", "/"))
            with sftp.open(target, "wb") as handle:
                handle.write(data)
        finally:
            sftp.close()
    log(f"Installed {target_relative}\n")


def _delete_rom_file(context: InstallCenterContext, target_relative: str, log: Callable[[str], None]):
    target_relative = normalize_mister_relative_path(target_relative)
    if context.offline:
        target = Path(resolve_mister_relative_path(context, target_relative))
        if target.exists() and target.is_file():
            target.unlink()
            log(f"Removed {target_relative}\n")
    else:
        target = resolve_mister_relative_path(context, target_relative)
        try:
            context.connection.run_command(f"rm -f {shlex.quote(target)}")
            log(f"Removed {target_relative}\n")
        except Exception as e:
            log(f"Could not remove {target_relative}: {e}\n")


def install_rom_item(item: dict, context: InstallCenterContext, log: Callable[[str], None], install_path: str | None = None):
    item_id = item.get("id")
    if not item_id:
        raise RuntimeError("ROM entry is missing an id.")
    download = item.get("download") or {}
    url = download.get("url")
    download_type = str(download.get("type") or "file").lower()
    install_path = normalize_mister_relative_path(install_path or item.get("default_install_path") or "/games")
    data = _download_rom_file(url, log)
    if download.get("sha256"):
        import hashlib
        if hashlib.sha256(data).hexdigest() != download["sha256"]:
            raise ValueError("ROM download checksum mismatch")
    installed_files = []

    if download_type == "archive":
        allowed_exts = _rom_install_extensions(item)
        with tempfile.TemporaryDirectory() as tmp:
            archive_path = Path(tmp) / "download.zip"
            archive_path.write_bytes(data)
            try:
                with zipfile.ZipFile(archive_path, "r") as archive:
                    seen = set()
                    total = 0
                    selected = []
                    for info in archive.infolist():
                        hub.safe_relative(info.filename.rstrip("/"))
                        if (info.external_attr >> 16) & 0o170000 == 0o120000:
                            raise ValueError("ROM archive contains a symbolic link")
                        if info.is_dir():
                            continue
                        name = Path(info.filename).name
                        if not name:
                            continue
                        ext = Path(name).suffix.lower()
                        if allowed_exts and ext not in allowed_exts:
                            continue
                        if name.casefold() in seen:
                            raise ValueError("ROM archive contains duplicate target names")
                        seen.add(name.casefold())
                        total += info.file_size
                        if total > recipes.MAX_PAYLOAD:
                            raise ValueError("ROM archive exceeds extraction limit")
                        selected.append((name, info))
                    for name, info in selected:
                        file_data = archive.read(info)
                        target_relative = normalize_mister_relative_path(join_remote_path(install_path, name))
                        _write_rom_file(context, target_relative, file_data, log)
                        installed_files.append(target_relative)
            except zipfile.BadZipFile:
                raise RuntimeError("The downloaded archive could not be opened.")
    else:
        filename = _rom_download_filename(item, url)
        target_relative = normalize_mister_relative_path(join_remote_path(install_path, filename))
        _write_rom_file(context, target_relative, data, log)
        installed_files.append(target_relative)

    if not installed_files:
        raise RuntimeError("No installable ROM files were found in the download.")

    manifest = _read_rom_manifest(context)
    manifest.setdefault("installed_roms", {})[item_id] = {
        "id": item_id,
        "name": item.get("name") or item_id,
        "system": item.get("system"),
        "installed_version": item.get("version"),
        "installed_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "install_path": install_path,
        "installed_files": installed_files,
        "source_catalog_version": item.get("version"),
    }
    _write_rom_manifest(context, manifest)
    log("ROM install manifest updated.\n")


def uninstall_rom_item(item: dict, context: InstallCenterContext, log: Callable[[str], None]):
    item_id = item.get("id")
    manifest = _read_rom_manifest(context)
    installed_roms = manifest.setdefault("installed_roms", {})
    entry = installed_roms.get(item_id)
    if not entry:
        log("This ROM is not tracked as installed.\n")
        return
    for target_relative in entry.get("installed_files") or []:
        _delete_rom_file(context, target_relative, log)
    installed_roms.pop(item_id, None)
    _write_rom_manifest(context, manifest)
    log("ROM install manifest updated.\n")


def check_rom_status(item: dict, context: InstallCenterContext) -> dict:
    item_id = item.get("id")
    catalog_version = item.get("version")
    manifest = _read_rom_manifest(context)
    entry = (manifest.get("installed_roms") or {}).get(item_id)
    if not entry:
        return {"state": "not_installed", "status_text": "Not installed", "installed": False, "update_available": False}

    installed_version = entry.get("installed_version")
    update_available = bool(catalog_version and installed_version and str(catalog_version) != str(installed_version))
    return {
        "state": "update_available" if update_available else "installed",
        "status_text": "Update available" if update_available else "Installed",
        "installed": True,
        "update_available": update_available,
        "installed_version": installed_version,
        "latest_version": catalog_version,
        "install_path": entry.get("install_path"),
    }

def action_supported(item: dict, status: dict, action: str) -> bool:
    category = item.get("category")
    item_type = item.get("type")
    state = (status or {}).get("state")
    installed = bool((status or {}).get("installed"))

    if category == "wallpaper_packs" or item_type == "wallpaper_pack":
        if action == "install_update":
            return True
        if action == "uninstall":
            return installed
        if action == "open_folder":
            return True
        return False

    if item_type == "rom" or category == "roms":
        if action == "install_update":
            return state in {"not_installed", "update_available"}
        if action == "uninstall":
            return installed
        if action == "choose_install_folder":
            return bool(item.get("allow_custom_install_path", False)) and not installed
        return False

    if action == "install_update":
        return state in {"not_installed", "update_available"}
    if action == "uninstall":
        return installed
    if action == "configure":
        return installed and (item.get("handler") in {"mister_emby", "update_all", "cifs_mount", "dav_browser", "ftp_save_sync", "ra_viewer", "retroachievement_cores"})
    if action == "run":
        return installed and item.get("handler") == "update_all"
    return False


def run_install_or_update(item: dict, context: InstallCenterContext, log: Callable[[str], None]):
    handler = item.get("handler") or item.get("id")
    category = item.get("category")
    item_type = item.get("type")

    if not _mode_allowed(item, context):
        raise RuntimeError("Not available in this mode")
    if hub.declarative(item):
        kind = item["backend"]["kind"]
        if kind == "downloader":
            status = check_item_status(item, context) if item["backend"]["ini"] else {}
            return recipes.install_database(item, context, log, status)
        if kind in {"script", "file", "archive"}:
            status = recipes.check_file_status(item, context)
            return recipes.install_files(item, context, log, status)
        if kind == "rom":
            return install_rom_item(item, context, log, install_path=item.get("_selected_install_path"))
        if kind == "wallpaper_pack":
            return install_wallpaper_pack(item, context, log)

    if item_type == "script" or category == "scripts":
        functions = SCRIPT_INSTALLERS.get(handler)
        if not functions:
            raise RuntimeError("This script does not have an Install Center installer yet.")
        install_online, install_local = functions[0], functions[1]
        if context.offline:
            install_local(context.sd_root, log)
        else:
            install_online(context.connection, log)
        return

    if item_type in {"extra", "core"} or category in {"extras", "cores"}:
        functions = EXTRA_HANDLERS.get(handler)
        if not functions:
            raise RuntimeError("This entry does not have an Install Center installer yet.")
        install_online, install_local = functions[2], functions[3]
        if handler == "retroachievement_cores":
            if context.offline:
                install_local(context.sd_root, log)
            else:
                install_online(context.connection, log)
        else:
            if context.offline:
                install_local(context.sd_root, log)
            else:
                install_online(context.connection, log)
        return

    if item_type == "rom" or category == "roms":
        install_rom_item(item, context, log, install_path=item.get("_selected_install_path"))
        return

    if item_type == "wallpaper_pack" or category == "wallpaper_packs":
        install_wallpaper_pack(item, context, log)
        return

    raise RuntimeError("Install is not available for this entry yet.")


def run_uninstall(item: dict, context: InstallCenterContext, log: Callable[[str], None], force_downloader: bool = False):
    handler = item.get("handler") or item.get("id")
    category = item.get("category")
    item_type = item.get("type")

    if not _mode_allowed(item, context):
        raise RuntimeError("Not available in this mode")
    if hub.declarative(item):
        kind = item["backend"]["kind"]
        if kind == "downloader":
            result = recipes.uninstall_database(item, context, log, force=force_downloader)
            if category == "scripts": log("Uninstall finished.\n")
            return result
        if kind in {"script", "file", "archive"}:
            return recipes.uninstall_files(item, context, log)
        if kind == "rom":
            return uninstall_rom_item(item, context, log)
        if kind == "wallpaper_pack":
            return uninstall_wallpaper_pack(item, context, log)

    if item_type == "script" or category == "scripts":
        functions = SCRIPT_INSTALLERS.get(handler)
        if not functions:
            raise RuntimeError("This script does not have an Install Center uninstaller yet.")
        uninstall_online, uninstall_local = functions[2], functions[3]
        if handler == "zaparoo":
            if context.offline:
                uninstall_local(context.sd_root, force=force_downloader)
            else:
                uninstall_online(context.connection, force=force_downloader)
        elif handler in {"misterfin", "mister_monitor", "user_profiles", "collection_launcher", "mister_hifi", "disc_tools"}:
            if context.offline:
                uninstall_local(context.sd_root, log, force=force_downloader)
            else:
                uninstall_online(context.connection, log, force=force_downloader)
        elif handler in {"syncthing", "ra_viewer"}:
            if context.offline:
                uninstall_local(context.sd_root, log)
            else:
                uninstall_online(context.connection, log)
        else:
            if context.offline:
                uninstall_local(context.sd_root)
            else:
                uninstall_online(context.connection)
        log("Uninstall finished.\n")
        return

    if item_type in {"extra", "core"} or category in {"extras", "cores"}:
        functions = EXTRA_HANDLERS.get(handler)
        if not functions:
            raise RuntimeError("This entry does not have an Install Center uninstaller yet.")
        uninstall_online, uninstall_local = functions[4], functions[5]
        if handler in {"mister_emby", "retroachievement_cores", "3s_arm", "3sx_mister", "dreamster", "mister_duke3d", "mister_quake", "mms2_gb_core", "paprium_megadrive", "sonic_mania_mister", "megavgmdrive", "physical_disc_cores", "solarus", "mister_dvd", "dvd_player", "misterzine_frontend"}:
            if context.offline:
                uninstall_local(context.sd_root, log, force=force_downloader)
            else:
                uninstall_online(context.connection, log, force=force_downloader)
        else:
            if context.offline:
                uninstall_local(context.sd_root, log)
            else:
                uninstall_online(context.connection, log)
        return

    if item_type == "rom" or category == "roms":
        uninstall_rom_item(item, context, log)
        return

    if item_type == "wallpaper_pack" or category == "wallpaper_packs":
        uninstall_wallpaper_pack(item, context, log)
        return

    raise RuntimeError("Uninstall is not available for this entry yet.")
