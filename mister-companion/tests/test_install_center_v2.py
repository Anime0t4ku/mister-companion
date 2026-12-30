"""Regression tests for the v2 hub. No real network, device or Downloader process."""
import copy
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch, Mock

from core import install_center as ic
from core import install_center_hub as hub
from core import install_center_recipes as recipes
from core import downloader_backend as downloader


def entry(id_):
    return copy.deepcopy(next(x for x in hub.BUNDLED_CATALOG["items"] if x["id"] == id_))


def future_item(original, id_):
    x=entry(original)
    x.update(id=id_,handler="declarative",name="Regression test")
    x["backend"].pop("legacy_handler",None)
    x["backend"].pop("compatibility",None)
    return x


def rule(phase="before_install"):
    return {"file":"/media/fat/MiSTer.ini","section":"Test-*","values":{"main":"test"},
            "write":"upsert","required":True,"apply_on":["install","update","repair"],
            "phase":phase,"uninstall":"remove_matching_keys","legacy_sections":[],"reboot":False}


def with_ini(x):
    x["backend"]["ini"]=[rule()]
    x["backend"]["requires"].append("ini.v1")
    return x


class HubTests(unittest.TestCase):
    def test_bundle_and_live_fallback(self):
        full=hub.validate_catalog(hub.BUNDLED_CATALOG)
        self.assertEqual(len(full["items"]),38)
        self.assertEqual(sum(x["backend"]["execution"]=="builtin" for x in full["items"]),23)
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/"catalog.json"
            with patch.object(hub,"_cache_path",return_value=path):
                with patch.object(hub,"download_bytes",return_value=json.dumps(full).encode()):
                    self.assertEqual(hub.load_catalog()["source"],hub.HUB_CATALOG_URL)
                with patch.object(hub,"download_bytes",side_effect=OSError):
                    self.assertEqual(hub.load_catalog()["source"],"cached")
                    path.write_text("invalid")
                    self.assertEqual(hub.load_catalog()["source"],"bundled")

    def test_new_entry_and_bad_targets(self):
        item=with_ini(future_item("auto_time","future_script"))
        hub.validate_entry(item)
        for path in ("/media/fat/../etc/test","/media/fat/MiSTer.ini"):
            bad=copy.deepcopy(item)
            bad["backend"]["files"][0]["path"]=path
            with self.assertRaises(ValueError): hub.validate_entry(bad)
        bad=copy.deepcopy(item)
        bad["backend"]["files"][0]["source"]["url"]="http://example.org/script"
        with self.assertRaises(ValueError):hub.validate_entry(bad)

    def test_future_capability_and_minimum(self):
        cat=copy.deepcopy(hub.BUNDLED_CATALOG)
        item=future_item("auto_time","future_script")
        item["backend"]["requires"].append("future.v3")
        cat["items"].append(item)
        self.assertEqual(len(hub.validate_catalog(cat)["items"]),38)
        cat["minimum_app_version"]="99.0.0"
        with self.assertRaises(ValueError):hub.validate_catalog(cat)


class FakeSFTP:
    def __init__(self,root):self.root=root
    def path(self,path):return self.root/path.removeprefix("/media/fat/")
    def lstat(self,path):return self.path(path).lstat()
    def mkdir(self,path):self.path(path).mkdir()
    def open(self,path,mode):return self.path(path).open(mode)
    def chmod(self,path,mode):self.path(path).chmod(mode)
    def posix_rename(self,a,b):self.path(a).replace(self.path(b))
    def rename(self,a,b):self.path(a).rename(self.path(b))
    def remove(self,path):self.path(path).unlink()
    def close(self):pass


class RecipeTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.context=ic.InstallCenterContext("offline",sd_root=str(self.root))
        self.log=lambda *a:None

    def new_file(self,ctx):
        item=with_ini(future_item("auto_time","future_script"))
        hub.validate_entry(item)
        path=self.root/"Scripts/auto_time.sh"
        ini=self.root/"MiSTer.ini"
        ini.write_bytes(b"; user settings\r\n[Test-*]\r\nmain=custom ; comment\r\nother=preserve\r\n")
        with patch.object(recipes,"download_bytes",return_value=b"#!/bin/sh\n# version 1.0\n"):
            ic.run_install_or_update(item,ctx,self.log)
        self.assertTrue(path.exists())
        self.assertIn(b"main=test ; comment",ini.read_bytes())
        self.assertTrue(ic.check_item_status(item,ctx)["installed"])
        ini.write_bytes(ini.read_bytes().replace(b"main=test",b"main=missing"))
        self.assertTrue(ic.check_item_status(item,ctx)["repair_action"])
        with patch.object(recipes,"download_bytes",side_effect=AssertionError("repair must not download")):
            ic.run_install_or_update(item,ctx,self.log)
        self.assertIn(b"main=test",ini.read_bytes())
        ic.run_uninstall(item,ctx,self.log)
        self.assertFalse(path.exists())
        self.assertIn(b"main=missing ; comment",ini.read_bytes())
        self.assertIn(b"other=preserve\r\n",ini.read_bytes())

    def test_file_install_ini_repair_uninstall_local(self):
        self.new_file(self.context)

    def test_file_install_ini_repair_uninstall_sftp(self):
        conn=Mock()
        conn.is_connected.return_value=True
        conn.client.open_sftp.side_effect=lambda:FakeSFTP(self.root)
        self.new_file(ic.InstallCenterContext("online",connection=conn))

    def test_database_scoped_repair_and_failure(self):
        item=with_ini(future_item("solarus","future_database"))
        db=item["backend"]["database"]
        db["id"]="test-db"
        hub.validate_entry(item)
        self.assertFalse(ic.batch_database_item(item))
        ini=self.root/"MiSTer.ini"
        original=b"; retained\n[MiSTer]\nfoo=bar\n"
        ini.write_bytes(original)
        calls=[]
        def run(root,id_,log=None):
            calls.append(id_)
            self.assertIn(b"main=test",ini.read_bytes())
            self.assertTrue(downloader.database_registered_local(root,id_))
        with patch.object(downloader,"run_named_database_local",side_effect=run):
            recipes.install_database(item,self.context,self.log,{})
            self.assertEqual(calls,["test-db"])
            ini.write_bytes(original)
            status=ic._apply_downloader_managed_status("declarative",self.context,{},presence_state={"recognized":True,"installed":True},item=item)
            self.assertTrue(status["repair_action"])
            recipes.install_database(item,self.context,self.log,status)
            self.assertEqual(calls,["test-db"])
        with patch.object(downloader,"uninstall_named_database_local",return_value=True) as un:
            recipes.uninstall_database(item,self.context,self.log)
            un.assert_called_once_with(str(self.root),"test-db",log=self.log,force=False)
        self.assertFalse(downloader.database_registered_local(str(self.root),"test-db"))
        ini.write_bytes(original)
        with patch.object(downloader,"run_named_database_local",side_effect=RuntimeError("failed")):
            with self.assertRaises(RuntimeError):recipes.install_database(item,self.context,self.log,{})
        self.assertEqual(ini.read_bytes(),original)
        self.assertFalse(downloader.database_registered_local(str(self.root),"test-db"))

    def test_archive_payload_and_traversal(self):
        a={"archive":{"source":{"kind":"url","url":"https://example.org/archive.zip"},"format":"zip",
                      "members":[{"member":"package/script.sh","path":"/media/fat/Scripts/test.sh","executable":True}]}}
        for name in ("package/script.sh","../invalid"):
            out=io.BytesIO()
            with zipfile.ZipFile(out,"w") as archive:archive.writestr(name,b"test")
            with patch.object(recipes,"download_bytes",return_value=out.getvalue()):
                if name.startswith(".."):
                    with self.assertRaises(ValueError): recipes._payloads(a)
                else:self.assertEqual(recipes._payloads(a),[("/media/fat/Scripts/test.sh",b"test",True)])

if __name__=="__main__":
    unittest.main()
