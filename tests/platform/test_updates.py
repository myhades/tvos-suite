"""Exercise release handling with an ephemeral signing key and isolated TV roots."""

import base64
import io
import json
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import patch
import zipfile

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

fixture = runpy.run_path(str(Path(__file__).with_name("test_lifecycle.py")))["Runtime"]
sys.path.insert(
    0, str(Path(__file__).resolve().parents[2] / "app/platform/webos/maintenance")
)
import ipk
import updates
import lifecycle as tv


class HomebrewMetadata(unittest.TestCase):
    def test_listing_matches_catalog(self):
        import tempfile
        root = Path(__file__).resolve().parents[2]
        build = runpy.run_path(str(root / "tools/release/homebrew.py"))["build"]
        info = json.loads((root / "app/appinfo.json").read_bytes())
        with tempfile.TemporaryDirectory() as tmp:
            dist = Path(tmp)
            package = dist / f"{info['id']}_{info['version']}_all.ipk"
            package.write_bytes(b"fixture")
            build(package, "myhades/tvos-suite")
            listing = (dist / "packages" / (info["id"] + ".yml")).read_text("utf8")
            catalog = json.loads((dist / "repo.json").read_bytes())["packages"][0]
            self.assertEqual(catalog["id"], info["id"])
            raw = "https://raw.githubusercontent.com/myhades/tvos-suite"
            icon = "assets/ui/launcher/app-icon-large.png"
            tag = catalog["manifest"]["ipkUrl"].split("/")[-2]
            self.assertEqual(catalog["iconUri"], f"{raw}/{tag}/{icon}")
            self.assertEqual(catalog["manifest"]["iconUri"], catalog["iconUri"])
            self.assertIn(f"iconUri: {raw}/main/{icon}", listing)
            self.assertFalse((dist / "app-icon-large.png").exists())
            self.assertTrue(catalog["manifest"]["rootRequired"])
            self.assertEqual(set(catalog["antiFeatures"]), {"NonFreeAssets", "Tracking"})
            for key, text in catalog["antiFeatures"].items():
                self.assertIn(f"  {key}: {json.dumps(text)}", listing)
            self.assertIn("Home Chooser", listing)
            self.assertNotIn("requiredACG", info)
            self.assertIn("home", info["appCategory"])


class Releases(unittest.TestCase):
    setUp = fixture.setUp
    upload = fixture.upload
    assert_user = fixture.assert_user

    def initialize(self, rename=False, stage=None):
        self.enterContext(patch.object(updates, "night", return_value="night-1"))
        foreground = patch.object(tv, "foreground", return_value=tv.ID)
        foreground.start()
        self.addCleanup(foreground.stop)
        self.upload()
        tv.activate(b"manager")
        tv.save(tv.ACTIVE, {**tv.read(tv.ACTIVE), "version": "0.1.0"})
        self.files["package/app/main.qml"] = b"newer"
        for name in tv.COVER_FILES:
            self.files["package/" + name] = (Path(__file__).resolve().parents[2] / name).read_bytes()
        # Use the real target manager with isolated test roots and OS stubs.
        manager = Path(tv.__file__).read_bytes() + b"""
import lifecycle as fixture
for name in ('APP', 'DATA', 'LIBRARY', 'INIT', 'STATE', 'WORK', 'ACTIVE', 'JOURNAL', 'PENDING',
             'SELECTION', 'register_package', 'active', 'present', 'foreground', 'stop_services',
             'start_services', 'stop_launcher', 'healthy', 'restore_home', 'check_platform'):
    globals()[name] = getattr(fixture, name)
"""
        if rename:
            self.files["support/shell/sound.py"] = self.files.pop("support/shell/volume.py")
            self.files["hooks/63-tvos-suite-media"] = self.files.pop("hooks/63-tvos-suite-snoopy")
            manager += b"""
COPIES['shell/sound.py'] = COPIES.pop('shell/volume.py')
SERVICES['media'] = SERVICES.pop('snoopy')
SERVICE_HOOKS.pop('snoopy')
SERVICE_HOOKS['media'] = '63-tvos-suite-media'
HOOKS = (RECOVERY, *SERVICE_HOOKS.values(), '70-tvos-suite-privacy')
"""
        m = {
            **tv.read(tv.ACTIVE),
            "version": "0.2.0",
            "build": "second",
            "managerSha256": tv.digest(manager),
            "files": {
                k: {"sha256": tv.digest(v), "size": len(v)}
                for k, v in self.files.items()
            },
        }
        if stage:
            m["prerelease"] = stage
        root = self.root / "candidate"
        tv.save(root / "appinfo.json", dict(id=tv.ID, main="app/main.qml", version=m["version"]))
        for name, data in self.files.items():
            if name.startswith("package/"):
                tv.atomic(root / name.removeprefix("package/"), data)
            elif name.startswith("hooks/"):
                tv.atomic(root / "bootstrap" / name, data)
        tv.save(root / "bootstrap/runtime.json", m)
        tv.atomic(root / "bootstrap/lifecycle.py", manager)
        package = self.root / ipk.package_name(tv.ID, m["version"])
        ipk.repack(root, tv.ID, [p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()], package)
        self.body = package.read_bytes()

        def register(tx, undo=False):
            archive = tv.WORK / ("previous.ipk" if undo else "next.ipk")
            expected = tx["ipk"]["previous" if undo else "sha256"]
            self.assertEqual(ipk.file_hash(archive), expected)
            target = tx["previous" if undo else "manifest"]
            names = {k.removeprefix("package/") for k in target["files"] if k.startswith("package/")}
            for path, data in ipk.contents(tv, archive, names | {"appinfo.json"}).items():
                tv.atomic(tv.APP / path, data)
        self.enterContext(patch.object(tv, "register_package", side_effect=register))
        self.doc = {k: m[k] for k in ("version", "build", "format", "id")}
        if stage:
            self.doc["prerelease"] = stage
        self.doc["files"] = {
            name: {"size": len(self.body), "sha256": tv.digest(self.body)}
            for name in (package.name, "icons.zip", "airplay.zip")
        }
        key = Ed25519PrivateKey.generate()
        public = self.root / "public.pem"
        public.write_bytes(
            key.public_key().public_bytes(
                serialization.Encoding.PEM,
                serialization.PublicFormat.SubjectPublicKeyInfo,
            )
        )
        payload = json.dumps(self.doc).encode()
        self.envelope = {
            "signature": base64.b64encode(key.sign(payload)).decode(),
            "payload": base64.b64encode(payload).decode(),
        }
        for name, value in (
            ("PUBLIC", public),
            (
                "request",
                lambda url: io.BytesIO(
                    json.dumps(self.envelope).encode()
                    if url.endswith("/release.json")
                    else self.body
                ),
            ),
        ):
            mock = patch.object(updates, name, value)
            mock.start()
            self.addCleanup(mock.stop)

    def test_release_progression(self):
        def release(stage, build):
            return {"version":"0.2.0", "prerelease":stage, "build":build}
        beta = release("beta.2", "b2")
        rc = release("rc.1", "rc")
        self.assertTrue(updates.newer(release("beta.10","b10"), beta))
        self.assertTrue(updates.newer(rc, beta))
        self.assertFalse(updates.newer(beta, rc))
        self.assertFalse(updates.newer(release(None,"rc"), rc))
        self.assertTrue(updates.newer(release(None,"final"), rc))
        self.assertFalse(updates.newer(rc, release(None,"final")))
        self.assertFalse(updates.newer(release(None,"rebuilt"), release(None,"stable")))

    def test_prerelease_components(self):
        self.initialize(stage="rc.1")
        for code in (404, 503):
            error = updates.HTTPError("https://example.org/latest", code, "", {}, None)
            with patch.object(updates, "stable", side_effect=error):
                if code == 404:
                    self.assertEqual(updates.component_release(tv,self.doc)["tag"], "v0.2.0-rc.1")
                    self.assertFalse(updates.newer(updates.latest(tv,self.doc), self.doc))
                    with self.assertRaises(updates.HTTPError):
                        updates.latest(tv, {"version":"0.2.0"})
                else:
                    with self.assertRaises(updates.HTTPError):
                        updates.component_release(tv,self.doc)
        with patch.object(updates, "stable", return_value={"version":"0.1.0"}):
            self.assertEqual(updates.component_release(tv,self.doc)["tag"], "v0.2.0-rc.1")
            with self.assertRaises(RuntimeError):
                updates.component_release(tv,dict(self.doc,build="different"))

    def test_beta_channel_only_affects_future_downloads(self):
        self.initialize(stage="beta.1")
        beta = dict(tag_name="v0.2.0-beta.1", prerelease=True, published_at="2026-01-02",
                    assets=[{"name":"release.json"}])
        releases = [beta, dict(beta, tag_name="v0.3.0", draft=True),
                    dict(beta, tag_name="resources-v2"), dict(beta, tag_name="v0.4.0", assets=[]),
                    dict(beta, tag_name="v0.1.0", prerelease=False)]
        original = updates.request
        urls = []

        def request(url):
            urls.append(url)
            if url == updates.RELEASES:
                return io.BytesIO(json.dumps(releases).encode())
            if url.endswith(".ipk"):
                updates.set_beta(tv, False)
            return original(url)

        with patch.object(updates, "request", request), patch.object(
            updates, "stable", return_value={"version":"0.1.0","build":"original","files":self.doc["files"]}
        ) as official:
            updates.perform(tv, {"action":"check"})
            self.assertNotIn(updates.RELEASES, urls)
            updates.set_beta(tv, True)
            updates.perform(tv, {"action":"check"})
            self.assertTrue(urls[-1].endswith("/v0.2.0-beta.1/release.json"))
            updates.perform(tv, {"action":"auto-setting", "enabled":True})
            self.assertTrue(updates.perform(tv, {"action":"automatic"})["queued"])
            self.assertIn("/v0.2.0-beta.1/", urls[-1])
            self.assertFalse((tv.DATA / "beta-updates").exists())
            self.assertTrue(tv.read(tv.PENDING)["standby"])
            updates.latest(tv)
            self.assertEqual(official.call_count, 2)

    def test_night_boundary(self):
        stamp = updates.datetime.datetime.fromisoformat
        def night(at):
            return updates.night(stamp(at).timestamp())
        self.assertIsNone(night("2026-12-17T19:59"))
        self.assertEqual(night("2026-12-17T20:00"), night("2026-12-18T05:59"))
        self.assertIsNone(night("2026-12-18T06:00"))
        self.assertNotEqual(night("2026-12-17T20:00"), night("2026-12-18T20:00"))

    def test_failed_check_consumes_night(self):
        self.initialize()
        updates.perform(tv, {"action":"auto-setting", "enabled":True})
        with patch.object(updates, "latest", side_effect=OSError) as fetch:
            with self.assertRaises(OSError):
                updates.perform(tv, {"action":"automatic"})
            self.assertEqual(updates.perform(tv, {"action":"automatic"}), {})
            fetch.assert_called_once()
        updates.perform(tv, {"action":"check"})
        self.assertEqual(updates.perform(tv, {"action":"automatic"}), {})
        with patch.object(updates, "night", return_value="night-2"):
            self.assertTrue(updates.perform(tv, {"action":"automatic"})["queued"])

    def test_check_history(self):
        self.initialize()
        self.assertEqual(updates.last_check(tv), 0)
        with patch.object(updates.time, "time", return_value=100000):
            result = updates.perform(tv, {"action": "check"})
        self.assertEqual(result["lastCheck"], 100000)
        self.assertEqual(result["build"], "second")
        self.assertEqual(updates.last_check(tv), 100000)
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        with patch.object(updates.time, "time", return_value=100010):
            self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        queued = updates.perform(tv, {"action": "check"})
        self.assertEqual(queued["lastCheck"], 100010)
        self.assertEqual(queued["build"], "second")
        updates.perform(tv, {"action": "auto-setting", "enabled": False})
        self.assertEqual(updates.last_check(tv), 100010)
        self.assert_user()

    def test_current_automatic_check(self):
        self.initialize()
        tv.save(tv.ACTIVE, {**tv.read(tv.ACTIVE), "version": "0.2.0"})
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        with patch.object(updates.time, "time", return_value=200000):
            updates.perform(tv, {"action": "automatic"})
        self.assertEqual(updates.last_check(tv), 200000)
        with patch.object(updates.time, "time", return_value=200010):
            updates.perform(tv, {"action": "automatic"})
            self.assertEqual(updates.last_check(tv), 200000)
            self.assertFalse(updates.perform(tv, {"action": "check"})["version"])
        self.assertEqual(updates.last_check(tv), 200010)
        self.assertNotIn("time", tv.read(tv.STATE / "last-check.json"))

    def test_signature(self):
        self.initialize()
        self.assertEqual(updates.perform(tv, {"action": "check"})["version"], "0.2.0")
        self.envelope["payload"] = base64.b64encode(b"{}").decode()
        with self.assertRaises(ValueError):
            updates.perform(tv, {"action": "check"})

    def test_install(self):
        self.initialize()
        request = {"action": "update", "version": "0.2.0", "token": "t"}
        updates.perform(tv, request)
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.1.0")
        self.assertFalse(tv.read(tv.PENDING)["standby"])
        self.assertTrue(tv.read(tv.STATE / "software.json")["queued"])
        install = {"action": "install-update", "version": "0.2.0", "build": "second"}
        with self.assertRaises(RuntimeError):
            updates.perform(tv, {**install, "build": "other"})
        updates.perform(tv, {**install, "enableAutomatic": True})
        tv.present.assert_called_with(after_update=True)
        self.assertTrue((tv.DATA / "automatic-updates").exists())
        self.assertFalse((tv.STATE / "software.json").exists())
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.2.0")
        self.assertEqual(tv.read(tv.ACTIVE)["baseVersion"], "0.2.0")
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"newer")
        tv.verify(tv.read(tv.ACTIVE))
        with self.assertRaises(RuntimeError):
            updates.perform(tv, request)
        self.assert_user()

    def test_failed_registration_trial_restores_base(self):
        self.initialize()
        updates.perform(tv, {"action": "update", "version": "0.2.0"})
        tv.present.side_effect = RuntimeError("no frame")
        with self.assertRaisesRegex(RuntimeError, "no frame"):
            updates.perform(tv, {"action": "install-update", "version": "0.2.0", "build": "second"})
        self.assertEqual(tv.read(tv.APP / "appinfo.json")["version"], "1")
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.1.0")
        tv.verify(tv.read(tv.ACTIVE))
        self.assert_user()

    def test_queued_update_uses_destination_registry(self):
        self.initialize(rename=True)
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        self.assertTrue((tv.DATA / "shell/volume.py").is_file())
        updates.perform(tv, {"action": "install-update", "version": "0.2.0", "build": "second"})
        self.assertFalse((tv.DATA / "shell/volume.py").exists())
        self.assertTrue((tv.DATA / "shell/sound.py").is_file())
        self.assertFalse((tv.INIT / "63-tvos-suite-snoopy").exists())
        self.assertTrue((tv.INIT / "63-tvos-suite-media").is_file())
        self.assertIn("snoopy", tv.stop_services.call_args_list[-2].args[0])
        tv.stop_services.assert_called_with(["companion"])
        self.assert_user()

    def test_standby(self):
        self.initialize()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        self.assertTrue(updates.perform(tv, {"action": "check"})["queued"])
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"updated")
        updates.perform(tv, {"action": "auto-setting", "enabled": False})
        self.assertFalse((tv.STATE / "next.py").exists())
        self.assert_user()

    def test_automatic_with_system_home(self):
        self.initialize()
        tv.SELECTION.unlink()
        tv.present.reset_mock()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        with patch.object(tv, "in_standby", return_value=True), patch.object(tv, "running", return_value=False):
            result = tv.dispatch({"action": "standby"}, None, (tv.STATE / "next.py").read_bytes())
        self.assertEqual(result["trial"], "second")
        self.assertFalse(tv.SELECTION.exists())
        self.assertFalse(set(tv.HOME_SERVICES).intersection(tv.healthy.call_args.args[0]))
        tv.present.assert_not_called()
        (tv.STATE / "presented").touch()
        with patch.object(tv, "running", return_value=True):
            tv.confirm_trial()
        self.assertEqual(tv.read(tv.ACTIVE)["build"], "second")
        self.assertFalse(tv.SELECTION.exists())

    def test_resident_standby(self):
        self.initialize()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        updates.perform(tv, {"action": "automatic"})

        def start():
            return tv.dispatch(
                {"action": "standby"}, None, (tv.STATE / "next.py").read_bytes()
            )

        tv.stop_launcher.reset_mock()
        tv.present.reset_mock()
        with (
            patch.object(tv, "in_standby", side_effect=[True, False]),
            patch.object(tv, "running", return_value=True),
        ):
            self.assertTrue(start()["deferred"])
        tv.stop_launcher.assert_not_called()
        with (
            patch.object(tv, "in_standby", return_value=True),
            patch.object(tv, "running", side_effect=[True, False, False, False]),
        ):
            self.assertEqual(start()["trial"], "second")
        tv.stop_launcher.assert_called_once()
        tv.present.assert_not_called()
        (tv.STATE / "presented").touch()
        with patch.object(tv, "running", return_value=True):
            tv.confirm_trial()
        self.assert_user()

    def test_cancel_corrupt(self):
        self.initialize()
        tv.save(tv.STATE / "cancel.json", {"token": "stop"})
        with self.assertRaises(InterruptedError):
            updates.perform(tv, {"action": "download", "token": "stop"})
        with self.assertRaises(InterruptedError):
            updates.perform(tv, {"action": "update", "version": "0.2.0", "token": "stop"})
        self.assertFalse((tv.STATE / "software.json").exists())
        self.body = self.body[:-1] + b"!"
        with self.assertRaises(RuntimeError):
            updates.perform(
                tv, {"action": "update", "version": "0.2.0", "token": "new"}
            )
        self.assertFalse(list(self.root.glob(".suite-download-*")))
        self.assertFalse((tv.STATE / "software.json").exists())
        self.assert_user()

    def test_manual_download_finishes_away_and_waits_for_confirmation(self):
        self.initialize()
        tv.foreground.return_value = "other-app"
        request = {"action": "update", "version": "0.2.0", "token": "start"}
        downloaded = updates.perform(tv, request)
        self.assertTrue(downloaded["queued"])
        self.assertEqual(downloaded, tv.read(tv.STATE / "software.json"))
        for name in tv.COVER_FILES:
            self.assertEqual((tv.WORK / "cover" / name).read_bytes(), self.files["package/" + name])
        with self.assertRaises(RuntimeError):
            updates.perform(tv, {**downloaded, "action": "install-update"})
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.1.0")
        self.assertTrue(updates.perform(tv, {"action": "check"})["queued"])
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(tv.read(tv.PENDING)["standby"])
        updates.perform(tv, {"action": "auto-setting", "enabled": False})
        self.assertFalse(tv.read(tv.PENDING)["standby"])
        tv.foreground.return_value = tv.ID
        updates.perform(tv, {**downloaded, "action": "install-update"})
        self.assertFalse((tv.DATA / "automatic-updates").exists())
        self.assert_user()

    def test_icons(self):
        self.initialize()
        path = self.root / "icons.zip"
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(updates.ICONS + "index.json", '{"schemaVersion":1,"apps":{}}')
        updates.stage_archive(tv, self.doc, path, True, False)
        tv.verify(tv.read(tv.ACTIVE))
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.1.0")
        self.assert_user()


del fixture

if __name__ == "__main__":
    unittest.main()
