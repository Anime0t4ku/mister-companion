"""Client-side declarative Install Center operations (online and mounted SD)."""
from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shlex
import stat
import tarfile
import tempfile
import threading
import uuid
import zipfile
from pathlib import Path, PurePosixPath

from core import downloader_backend as downloader
from core.install_center_hub import download_bytes, decode_json, safe_target, safe_relative, safe_url, require
from core.scripts_version_check import parse_script_version, is_version_older

MANIFEST = "/media/fat/Scripts/.config/mister_companion/install_center/installed_recipes.json"
MAX_PAYLOAD = 512 * 1024 * 1024
MAX_CONFIG = 4 * 1024 * 1024
_LOCK = threading.RLock()


class DeviceFiles:
    """Fixed SD-root file operations; remote names are quoted and never evaluated."""
    def __init__(self, context):
        self.context = context
        self.local = context.offline
        self.root = Path(context.sd_root).expanduser().resolve() if self.local else None
        self.conn = context.connection

    def _local_path(self, path):
        safe_target(path)
        require(self.root is not None and self.root.is_dir(), "No SD card selected")
        components = path[len("/media/fat/"):].split("/")
        p = self.root
        for part in components:
            p = p / part
            require(not p.is_symlink(), f"Symbolic link target refused: {path}")
        require(p.resolve().is_relative_to(self.root), "Target outside SD root")
        return p

    def _remote_path(self, sftp, path, create=False):
        safe_target(path)
        components = path[len("/media/fat/"):].split("/")
        current = "/media/fat"
        for i, part in enumerate(components):
            current += "/" + part
            try:
                info = sftp.lstat(current)
                require(not stat.S_ISLNK(info.st_mode), f"Symbolic link target refused: {current}")
                if i < len(components)-1:
                    require(stat.S_ISDIR(info.st_mode), f"Not a directory: {current}")
            except FileNotFoundError:
                if create and i < len(components)-1:
                    sftp.mkdir(current)
        return path

    def read(self, path, limit=MAX_CONFIG):
        if self.local:
            p = self._local_path(path)
            if not p.exists(): return None
            require(p.is_file() and p.stat().st_size <= limit, f"Invalid or oversized file: {path}")
            return p.read_bytes()
        sftp = self.conn.client.open_sftp()
        try:
            self._remote_path(sftp,path)
            try:
                info=sftp.lstat(path)
                require(stat.S_ISREG(info.st_mode) and info.st_size<=limit,f"Invalid or oversized file: {path}")
                with sftp.open(path,"rb") as file:
                    value=file.read(limit+1)
                require(len(value)<=limit,f"File too large: {path}")
                return value
            except FileNotFoundError:
                return None
        finally:
            sftp.close()

    def exists(self, path):
        if self.local:
            return self._local_path(path).is_file()
        sftp=self.conn.client.open_sftp()
        try:
            self._remote_path(sftp,path)
            try: return stat.S_ISREG(sftp.lstat(path).st_mode)
            except FileNotFoundError: return False
        finally: sftp.close()

    def write(self,path,data,executable=False):
        if self.local:
            p=self._local_path(path);p.parent.mkdir(parents=True,exist_ok=True)
            mode=p.stat().st_mode & 0o777 if p.exists() else 0o644
            temp=None
            try:
                with tempfile.NamedTemporaryFile(dir=p.parent,delete=False) as handle:
                    temp=Path(handle.name);handle.write(data)
                try: temp.chmod(mode | (0o111 if executable else 0))
                except OSError: pass  # FAT/Windows permission semantics
                os.replace(temp,p)
            finally:
                if temp is not None:temp.unlink(missing_ok=True)
            return
        sftp=self.conn.client.open_sftp()
        temp=path+".mc-"+uuid.uuid4().hex+".tmp"
        try:
            self._remote_path(sftp,path,create=True)
            try:
                info=sftp.lstat(path)
                require(stat.S_ISREG(info.st_mode),"Cannot replace non-file")
                mode=info.st_mode & 0o777
            except FileNotFoundError:
                mode=0o644
            with sftp.open(temp,"wb") as file:file.write(data)
            try:sftp.chmod(temp,mode | (0o111 if executable else 0))
            except OSError:pass
            try:sftp.posix_rename(temp,path)
            except (OSError,AttributeError):
                # Older SFTP servers may not implement posix-rename. Use atomic
                # same-directory mv with literal quoted operands, not hub commands.
                result=self.conn.run_command("mv -f "+shlex.quote(temp)+" "+shlex.quote(path)+" && printf MC_REPLACED")
                require("MC_REPLACED" in str(result),"Remote file replacement failed")
        finally:
            try:sftp.remove(temp)
            except OSError:pass
            sftp.close()

    def remove(self,path):
        if self.local:
            self._local_path(path).unlink(missing_ok=True);return
        sftp=self.conn.client.open_sftp()
        try:
            self._remote_path(sftp,path)
            try:sftp.remove(path)
            except FileNotFoundError:pass
        finally:sftp.close()


def _manifest(io_):
    raw=io_.read(MANIFEST)
    if raw is None:return {"schema_version":1,"items":{}}
    value=decode_json(raw)
    require(isinstance(value,dict) and value.get("schema_version")==1 and isinstance(value.get("items"),dict),
            "Invalid Install Center installation manifest")
    return value


def _save_manifest(io_, manifest):
    io_.write(MANIFEST,(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n").encode())


_SECTION=re.compile(r"^\s*\[([^\[\]\r\n]+)\]\s*(?:[;#].*)?$")
_KEY=re.compile(r"^(\s*)([A-Za-z0-9_.-]+)(\s*=\s*)(.*)$")
_COMMENT=re.compile(r"(\s+[;#].*)$")


class IniText:
    """Lossless line-oriented editor. Treat section asterisks as literal."""
    def __init__(self, raw):
        text=(raw or b"").decode("utf-8-sig")
        self.bom=bool(raw and raw.startswith(b"\xef\xbb\xbf"))
        self.newline="\r\n" if "\r\n" in text else "\n"
        self.lines=text.splitlines(keepends=True)
        self.changed=False

    def _section(self,section):
        hits=[]
        for i,line in enumerate(self.lines):
            match=_SECTION.match(line.rstrip("\r\n"))
            if match and match.group(1).casefold()==section.casefold():hits.append(i)
        require(len(hits)<=1,f"Duplicate INI section [{section}]")
        if not hits:return None
        start=hits[0]
        end=next((i for i in range(start+1,len(self.lines)) if _SECTION.match(self.lines[i].rstrip("\r\n"))),len(self.lines))
        return start,end

    def _key(self,section,key):
        bounds=self._section(section)
        if bounds is None:return None
        found=[]
        for i in range(bounds[0]+1,bounds[1]):
            match=_KEY.match(self.lines[i].rstrip("\r\n"))
            if match and match.group(2).casefold()==key.casefold():
                value=match.group(4);comment=_COMMENT.search(value)
                clean=(value[:comment.start()] if comment else value).strip()
                found.append((i,match,clean,comment.group(0) if comment else ""))
        require(len(found)<=1,f"Duplicate INI key [{section}] {key}")
        return found[0] if found else None

    def get(self,section,key):
        found=self._key(section,key)
        return found[2] if found else None

    def ensure(self,section,key,value,if_absent=False):
        found=self._key(section,key)
        if found:
            if found[2]==value or if_absent:return False
            i,match,_,comment=found
            ending="\r\n" if self.lines[i].endswith("\r\n") else "\n" if self.lines[i].endswith("\n") else ""
            self.lines[i]=match.group(1)+match.group(2)+match.group(3)+value+comment+ending
        else:
            bounds=self._section(section)
            if bounds is None:
                if self.lines and not self.lines[-1].endswith(("\n","\r")):self.lines[-1]+=self.newline
                if self.lines and self.lines[-1].strip():self.lines.append(self.newline)
                self.lines.append("["+section+"]"+self.newline)
                end=len(self.lines)
            else:
                end=bounds[1]
                if end and not self.lines[end-1].endswith(("\n","\r")):self.lines[end-1]+=self.newline
            self.lines.insert(end,key+"="+value+self.newline)
        self.changed=True
        return True

    def remove_matching(self,section,key,value):
        found=self._key(section,key)
        if found and found[2]==value:
            self.lines.pop(found[0]);self.changed=True;return True
        return False

    def bytes(self):
        return (("\ufeff" if self.bom else "")+"".join(self.lines)).encode("utf-8")


def ini_state(item,io_):
    missing=False;legacy=False
    docs={}
    for rule in item["backend"].get("ini",[]):
        path=rule["file"]
        if path not in docs:docs[path]=IniText(io_.read(path))
        doc=docs[path];section=rule["section"]
        for key,value in rule["values"].items():
            current=doc.get(section,key)
            if rule["required"] and (current is None or (rule["write"]=="upsert" and current!=value)):missing=True
        for old in rule["legacy_sections"]:
            if all(doc.get(old["section"],key)==value for key,value in old["values"].items()):legacy=True
    return missing,legacy


def apply_ini_status(item,context,status):
    if not item["backend"].get("ini") or not status.get("installed") or status.get("manual_install"):
        return status
    missing,legacy=ini_state(item,DeviceFiles(context))
    if legacy:
        status.update(state="update_available",status_text="Update available",install_label="Update",
                      update_available=True,install_enabled=True,ini_migration_required=True)
    elif missing:
        status.update(state="installed",status_text="⚠ MiSTer.ini entry missing",install_label="Add INI Entry",
                      update_available=False,install_enabled=True,repair_action=True)
    return status


class IniTransaction:
    def __init__(self,io_,record,log):
        self.io=io_;self.record=record;self.log=log;self.snapshots={}
        self.ownership=record.setdefault("ini",[])
    def _change(self,path,before,after):
        if before==after:return
        if path not in self.snapshots:self.snapshots[path]=(before,after)
        else:self.snapshots[path]=(self.snapshots[path][0],after)
        self.io.write(path,after)
    def apply(self,item,operation,phase=None):
        for rule in item["backend"].get("ini",[]):
            if operation not in rule["apply_on"] or (phase and rule["phase"]!=phase):continue
            path=rule["file"];before=self.io.read(path);doc=IniText(before);section=rule["section"]
            for key,value in rule["values"].items():
                current=doc.get(section,key)
                if doc.ensure(section,key,value,rule["write"]=="if_absent"):
                    prev=next((r for r in self.ownership if (r["file"],r["section"].casefold(),r["key"].casefold())==(path,section.casefold(),key.casefold())),None)
                    if prev:
                        # If the user edited the key since our previous install,
                        # retain that latest user value for conditional restoration.
                        if current!=prev["value"]:prev["previous"]=current
                        prev["value"]=value;prev["uninstall"]=rule["uninstall"]
                    else:
                        self.ownership.append(dict(file=path,section=section,key=key,value=value,previous=current,uninstall=rule["uninstall"]))
            for old in rule["legacy_sections"]:
                if all(doc.get(old["section"],k)==v for k,v in old["values"].items()):
                    for key,value in old["values"].items():doc.remove_matching(old["section"],key,value)
            if doc.changed:
                self._change(path,before,doc.bytes());self.log(f"Updated [{section}] in {path}.\n")
    def remove_owned(self):
        for rule in self.ownership:
            path=rule["file"];safe_target(path)
            require(path=="/media/fat/MiSTer.ini" or (path.startswith("/media/fat/Scripts/.config/") and path.lower().endswith(".ini")),"Invalid recorded INI path")
            if rule.get("uninstall")=="keep":continue
            before=self.io.read(path);doc=IniText(before)
            if doc.get(rule["section"],rule["key"])!=rule["value"]:continue
            previous=rule.get("previous")
            if previous is None:doc.remove_matching(rule["section"],rule["key"],rule["value"])
            else:doc.ensure(rule["section"],rule["key"],previous)
            if doc.changed:self._change(path,before,doc.bytes())
    def rollback(self):
        for path,(before,after) in reversed(list(self.snapshots.items())):
            # Do not overwrite another application's edits.
            try:
                if self.io.read(path)==after:
                    if before is None:self.io.remove(path)
                    else:self.io.write(path,before)
            except Exception as exc:self.log(f"Could not restore {path}: {exc}\n")


def _status(installed,update=False):
    return {"state":"update_available" if update else "installed" if installed else "not_installed",
            "status_text":"Update available" if update else "Installed" if installed else "Not installed",
            "installed":installed,"update_available":update}


def check_file_status(item,context,check_latest=False,log=None):
    b=item["backend"];io_=DeviceFiles(context)
    tests=[io_.exists(x) for x in b["detection"]["paths"]]
    installed=all(tests) if b["detection"]["match"]=="all" else any(tests)
    result=_status(installed)
    if not installed:return result
    method=b["update"]["method"]
    if method=="script_version":
        raw=io_.read(b["update"]["version_path"])
        version=parse_script_version((raw or b"").decode("utf-8",errors="ignore"))
        latest="";error=""
        if check_latest:
            try:
                if log:log(f"Checking latest {PurePosixPath(b['update']['version_path']).name} version...\n")
                latest=parse_script_version(download_bytes(b["update"]["source_url"],limit=MAX_CONFIG).decode("utf-8",errors="ignore"))
            except Exception as exc:error=str(exc)
        available=bool(check_latest and (not version or (latest and is_version_older(version,latest))))
        result.update(installed_version=version,latest_version=latest,latest_error=error)
        if available:
            result.update(_status(True,True),install_label="Update",install_enabled=True)
            result["status_text"]="Update available ("+(f"{version} → {latest}" if version and latest else version or (f"unknown → {latest}" if latest else "unknown installed version"))+")"
        elif version:result["status_text"]=f"Installed ({version})"
        elif check_latest and error:result["status_text"]="Installed (update check failed)"
    elif method=="manifest_version":
        record=_manifest(io_)["items"].get(item["id"],{})
        old=str(record.get("version") or "");latest=str(item.get("version") or "")
        if check_latest and latest and old!=latest:result.update(_status(True,True),install_label="Update",install_enabled=True)
        result.update(installed_version=old,latest_version=latest)
    # A new recipe must not remove manually installed, untracked files.
    if item.get("handler")=="declarative" and not _manifest(io_)["items"].get(item["id"]):
        result.update(state="manual_install",status_text="Manual install found",install_label="Migrate / Update",
                      manual_install=True,install_enabled=True,uninstall_enabled=False,update_available=True)
    return apply_ini_status(item,context,result)


def _download_source(source):
    if source["kind"]=="url":
        url=source["url"]
    else:
        data=decode_json(download_bytes("https://api.github.com/repos/"+source["repo"]+"/releases/latest"))
        asset=next((a for a in data.get("assets",[]) if str(a.get("name","")).endswith(source["asset_suffix"])),None)
        require(asset is not None,"Required release asset not found")
        url=asset["browser_download_url"]
    data=download_bytes(url,limit=MAX_PAYLOAD,timeout=60)
    if source.get("sha256"):require(hashlib.sha256(data).hexdigest()==source["sha256"],"Download checksum mismatch")
    return data


def _payloads(b):
    output=[]
    for f in b.get("files",[]):output.append((f["path"],_download_source(f["source"]),f["executable"]))
    if b.get("archive"):
        a=b["archive"];data=_download_source(a["source"])
        requested={x["member"]:x for x in a["members"]};found={};total=0
        if a["format"]=="zip":
            with zipfile.ZipFile(io.BytesIO(data)) as archive:
                for info in archive.infolist():
                    name=info.filename.rstrip("/")
                    safe_relative(name)
                    require(not stat.S_ISLNK(info.external_attr>>16),"Archive contains a symlink")
                    if info.filename in requested:
                        require(not info.is_dir() and info.filename not in found,"Invalid duplicate archive member")
                        total+=info.file_size;require(total<=MAX_PAYLOAD,"Archive exceeds extraction limit")
                        found[info.filename]=archive.read(info)
        else:
            with tarfile.open(fileobj=io.BytesIO(data),mode="r:gz") as archive:
                for info in archive:
                    safe_relative(info.name.rstrip("/"))
                    require(info.isfile() or info.isdir(),"Archive contains a link or special file")
                    if info.name in requested:
                        require(info.isfile() and info.name not in found,"Invalid duplicate archive member")
                        total+=info.size;require(total<=MAX_PAYLOAD,"Archive exceeds extraction limit")
                        handle=archive.extractfile(info);require(handle is not None,"Missing archive member")
                        found[info.name]=handle.read()
        require(found.keys()==requested.keys(),"Archive is missing a required member")
        for name,f in requested.items():output.append((f["path"],found[name],f["executable"]))
    require(sum(len(x[1]) for x in output)<=MAX_PAYLOAD,"Recipe exceeds download limit")
    require(len({x[0] for x in output})==len(output),"Duplicate installation target")
    return output


def _device_args(context):
    return context.sd_root if context.offline else context.connection


def _db_func(context,base):
    return getattr(downloader,base+("_local" if context.offline else "_online"))


def install_database(item,context,log,status):
    b=item["backend"];db=b["database"];target=_device_args(context)
    # Existing simple DB recipes have no additional configuration; use the exact
    # established registration and scoped Downloader sequence, including deferral.
    if not b["ini"]:
        original=_db_func(context,"ensure_database_source")(target,db["id"],db["url"],filter_value=db["filter"])
        try:_db_func(context,"run_named_database")(target,db["id"],log=log)
        except Exception:
            _db_func(context,"restore")(target,original);raise
        return reboot_result(item,"install")
    with _LOCK:
        io_=DeviceFiles(context);manifest=_manifest(io_);record=manifest["items"].setdefault(item["id"],{})
        txn=IniTransaction(io_,record,log);original=None
        operation="repair" if status.get("repair_action") else "update" if status.get("installed") else "install"
        try:
            if operation=="repair":txn.apply(item,"repair")
            else:
                original=_db_func(context,"ensure_database_source")(target,db["id"],db["url"],filter_value=db["filter"])
                txn.apply(item,operation,"before_install")
                _db_func(context,"run_named_database")(target,db["id"],log=log)
                txn.apply(item,operation,"after_install")
            _save_manifest(io_,manifest)
        except Exception:
            txn.rollback()
            if original is not None:_db_func(context,"restore")(target,original)
            raise
        return reboot_result(item,"install",operation)


def uninstall_database(item,context,log,force=False):
    b=item["backend"];db=b["database"];target=_device_args(context)
    with _LOCK:
        io_=DeviceFiles(context) if b["ini"] else None
        manifest=_manifest(io_) if io_ else None
        record=(manifest["items"].get(item["id"],{}) if manifest else {})
        txn=IniTransaction(io_,record,log) if io_ else None
        original=_db_func(context,"ensure_database_source")(target,db["id"],db["url"],filter_value=db["filter"])
        try:
            native=_db_func(context,"uninstall_named_database")(target,db["id"],log=log,force=force)
            if not native:
                _db_func(context,"ensure_database_source")(target,db["id"],db["url"],filter_value="!all")
                _db_func(context,"run_named_database")(target,db["id"],log=log)
                _db_func(context,"remove_database_source")(target,db["id"])
            elif item.get("handler")=="declarative":
                _db_func(context,"remove_database_source")(target,db["id"])
            if txn:
                txn.remove_owned();manifest["items"].pop(item["id"],None);_save_manifest(io_,manifest)
        except Exception:
            if txn:txn.rollback()
            _db_func(context,"restore")(target,original);raise
        return reboot_result(item,"uninstall")


def install_files(item,context,log,status):
    b=item["backend"];io_=DeviceFiles(context)
    legacy=item.get("handler")!="declarative" and not b["ini"]
    operation="repair" if status.get("repair_action") else "update" if status.get("installed") else "install"
    with _LOCK:
        payloads=[] if operation=="repair" else _payloads(b)
        if legacy:
            for path,data,executable in payloads:io_.write(path,data,executable)
            log(f"{item.get('name')} installed successfully.\n")
            if context.offline:log("Run it from the MiSTer Scripts menu after booting this SD card.\n")
            return None
        manifest=_manifest(io_);record=manifest["items"].setdefault(item["id"],{})
        txn=IniTransaction(io_,record,log);snapshots={}
        try:
            if operation=="repair":txn.apply(item,"repair")
            else:
                txn.apply(item,operation,"before_install")
                for path,data,executable in payloads:
                    old=io_.read(path,limit=MAX_PAYLOAD);snapshots[path]=(old,data,executable)
                    io_.write(path,data,executable)
                    record.setdefault("files",{})[path]=hashlib.sha256(data).hexdigest()
                    log(f"Installed {path}\n")
                txn.apply(item,operation,"after_install")
                record["version"]=item.get("version")
            _save_manifest(io_,manifest)
        except Exception:
            txn.rollback()
            for path,(old,new,executable) in reversed(list(snapshots.items())):
                try:
                    if io_.read(path,limit=MAX_PAYLOAD)==new:
                        if old is None:io_.remove(path)
                        else:io_.write(path,old,executable)
                except Exception as exc:log(f"Could not restore {path}: {exc}\n")
            raise
        return reboot_result(item,"install",operation)


def uninstall_files(item,context,log):
    b=item["backend"];io_=DeviceFiles(context)
    with _LOCK:
        if item.get("handler")!="declarative" and not b["ini"]:
            for f in b.get("files",[]):io_.remove(f["path"])
            log("Uninstall finished.\n");return None
        manifest=_manifest(io_);record=manifest["items"].get(item["id"])
        legacy=item.get("handler")!="declarative"
        require(record is not None or legacy,"No tracked installation found")
        record=record or {}
        txn=IniTransaction(io_,record,log)
        # Preserve user-modified content; only delete files identical to our
        # recorded installed payload. No directory recursion.
        for path,digest in record.get("files",{}).items():
            safe_target(path)
            raw=io_.read(path,limit=MAX_PAYLOAD)
            if raw is not None and hashlib.sha256(raw).hexdigest()==digest:io_.remove(path)
            elif raw is not None:log(f"Preserved modified file {path}\n")
        if legacy:
            for f in b.get("files",[]):
                if f["path"] not in record.get("files",{}):io_.remove(f["path"])
        txn.remove_owned()
        manifest["items"].pop(item["id"],None);_save_manifest(io_,manifest)
        log("Uninstall finished.\n")
        return reboot_result(item,"uninstall")


def reboot_result(item,operation,phase=None):
    b=item["backend"]
    if b.get("result",{}).get(operation)=="soft_reboot" or any(r["reboot"] for r in b.get("ini",[])):
        name=item.get("name",item["id"])
        return {"soft_reboot_required":True,"soft_reboot_title":"Soft Reboot Required",
                "soft_reboot_message":f"A soft reboot is required to apply the {name} changes.\n\nDo you want to soft reboot MiSTer now?"}
    return None
