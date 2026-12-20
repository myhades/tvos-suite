"""Exercise the actual transaction on a private filesystem, never the TV."""

import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools/device"))
import lifecycle as tv
import payload


class Runtime(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        state, work = root / "data/lifecycle", root / "work"
        self.root = root
        paths = dict(
            LUNA_DEV=root / "luna",
            AIRPLAY=root / "component",
            PRIVATE_TREES=(root / "qt", root / "component", root / "media"),
            CACHE=root / "cache",
            APP=root / "ipk",
            DATA=root / "data",
            INIT=root / "init",
            STATE=state,
            WORK=work,
            ACTIVE=state / "installed.json",
            JOURNAL=state / "transaction.json",
            PENDING=work / "pending.json",
            SELECTION=root / "data/shell/selection.json",
        )
        mock = patch.multiple(tv, **paths)
        mock.start()
        self.addCleanup(mock.stop)
        tv.save(tv.APP / "appinfo.json", {"id": tv.ID, "version": "1"})
        tv.save(tv.SELECTION, {"previous": "lg"})
        tv.atomic(tv.APP / "app/main.qml", b"existing", 0o644)
        tv.atomic(tv.DATA / "screensaver/photos/family.jpg", b"user")
        tv.atomic(tv.DATA / "companion/config", b"paired")
        self.files = payload.hooks()
        self.files["package/app/platform/webos/qml_permissions.py"] = b"# helper"
        for name, src in tv.COPIES.items():
            body = b"# helper\n"
            self.files["support/" + name] = self.files["package/app/" + src] = body
        self.files["package/app/main.qml"] = b"updated"
        self.files["package/assets/stable.jpg"] = b"image"
        for name in (
            "active",
            "ensure_qml_permissions",
            "stop_launcher",
            "stop_services",
            "start_services",
            "present",
            "healthy",
            "restore_home",
        ):
            stub = patch.object(tv, name, return_value=False)
            stub.start()
            self.addCleanup(stub.stop)

    def upload(self, manager=b"manager"):
        m = {
            "id": tv.ID,
            "format": 1,
            "version": "1",
            "build": "new",
            "managerSha256": tv.digest(manager),
            "files": {k: {"sha256": tv.digest(v), "size": len(v)} for k, v in self.files.items()},
        }
        changes = tv.plan(m)
        data = b"".join(self.files[k] for k in sorted(changes) if k in self.files)
        return tv.stage(m, changes, io.BytesIO(data))

    def assert_user(self):
        self.assertEqual((tv.DATA / "screensaver/photos/family.jpg").read_bytes(), b"user")
        self.assertEqual((tv.DATA / "companion/config").read_bytes(), b"paired")
        self.assertEqual(tv.read(tv.SELECTION), {"previous": "lg"})
        self.assertFalse(tv.JOURNAL.exists())
        self.assertFalse(tv.WORK.exists())

    def test_commit_and_remove_only_obsolete(self):
        self.upload()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")
        tv.activate(b"manager")
        self.assert_user()
        self.assertEqual(self.upload()["changed"], 0)
        del self.files["package/assets/stable.jpg"]
        self.assertEqual(self.upload()["changed"], 1)
        tv.activate(b"manager")
        self.assertFalse((tv.APP / "assets/stable.jpg").exists())
        self.assert_user()

    def test_first_install_from_package(self):
        self.upload()
        manifest = tv.read(tv.PENDING)["manifest"]
        tv.cleanup()
        tv.SELECTION.unlink()
        bundle = tv.APP / "bootstrap"
        tv.save(bundle / "runtime.json", manifest)
        tv.atomic(bundle / "lifecycle.py", b"manager")
        for key, body in self.files.items():
            if key.startswith("package/"):
                tv.atomic(tv.target(key), body, 0o644)
            elif key.startswith("hooks/"):
                tv.atomic(bundle / key, body)
        with patch.object(tv, "profile") as profile:
            tv.install_local()
            profile.assert_not_called()
            self.assertFalse(tv.SELECTION.exists())
            self.assertNotIn("shell", tv.healthy.call_args.args[0])
            tv.ensure_qml_permissions.assert_called_once_with()
        tv.verify(manifest)
        self.assertEqual(tv.read(tv.ACTIVE), manifest)
        self.assertFalse(tv.WORK.exists())

    def test_repair_even_when_files_match(self):
        self.upload()
        tv.activate(b"manager")
        tv.ensure_qml_permissions.assert_not_called()
        tv.stage(tv.read(tv.ACTIVE), {}, io.BytesIO(), repair=True)
        tv.activate(b"manager")
        tv.ensure_qml_permissions.assert_called_once_with()

    def test_permission_failure_before_first_launch(self):
        self.upload()
        tv.ensure_qml_permissions.side_effect = RuntimeError("registration failed")
        with self.assertRaisesRegex(RuntimeError, "registration failed"):
            tv.activate(b"manager", install=True)
        tv.present.assert_not_called()
        self.assertFalse(tv.ACTIVE.exists())
        self.assert_user()

    def test_truncated_upload(self):
        self.upload()
        pending = tv.read(tv.PENDING)
        with self.assertRaisesRegex(RuntimeError, "Bad upload"):
            tv.dispatch(dict(action="stage", **pending), io.BytesIO(b""), b"manager")
        self.assert_user()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")

    def test_foreign_staging_directory(self):
        tv.private(tv.WORK)
        tv.atomic(tv.WORK / "other", b"unrelated")
        with self.assertRaisesRegex(RuntimeError, "Unrecognized"):
            self.upload()
        self.assertEqual((tv.WORK / "other").read_bytes(), b"unrelated")

    def test_tampered(self):
        self.upload()
        tv.blob("package/app/main.qml").write_bytes(b"corrupt")
        with self.assertRaises(RuntimeError):
            tv.activate(b"manager")
        tv.stop_services.assert_not_called()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")

    def test_drift(self):
        self.upload()
        (tv.APP / "app/main.qml").write_bytes(b"manual")
        with self.assertRaises(RuntimeError):
            tv.activate(b"manager")
        tv.stop_services.assert_not_called()

    def test_failure_after_switch(self):
        self.upload()
        tv.present.side_effect = RuntimeError("no frame")
        with self.assertRaises(RuntimeError):
            tv.activate(b"manager")
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")
        self.assertFalse(tv.ACTIVE.exists())
        self.assert_user()

    def test_staged_manager_mismatch(self):
        self.upload()
        with self.assertRaisesRegex(RuntimeError, "Manager differs"):
            tv.activate(b"# different")
        tv.stop_services.assert_not_called()
        self.assertFalse(tv.JOURNAL.exists())

    def test_manager_rollback_at_commit(self):
        self.upload(b"# replacement")
        manager = tv.STATE / "recover.py"
        tv.atomic(manager, b"# previous", 0o640)
        original = tv.save
        def fail_manifest(path, data):
            if path == tv.ACTIVE:
                self.assertEqual(manager.read_bytes(), b"# replacement")
                raise OSError("interrupted commit")
            original(path, data)
        with patch.object(tv, "save", side_effect=fail_manifest):
            with self.assertRaisesRegex(OSError, "interrupted commit"):
                tv.activate(b"# replacement")
        self.assertEqual(manager.read_bytes(), b"# previous")
        self.assertEqual(manager.stat().st_mode & 0o777, 0o640)
        self.assertFalse((tv.STATE / "transaction.py").exists())
        self.assert_user()

    def test_retired_support_is_checked(self):
        self.upload(b"# previous")
        tv.activate(b"# previous")
        key = "shell/volume.py"
        path = tv.DATA / key
        old = tv.read(tv.ACTIVE)
        self.files.pop("support/" + key)
        with patch.dict(tv.COPIES):
            del tv.COPIES[key]
            path.write_bytes(b"edited")
            with self.assertRaisesRegex(RuntimeError, "Modified obsolete"):
                self.upload()
            path.write_bytes(b"# helper\n")
            self.upload(b"# next")
            tv.activate(b"# next")
            self.assertFalse(path.exists())
            self.assertNotIn(key, tv.read(tv.ACTIVE)["supportSources"])
            self.assertIn(key, old["supportSources"])

    def test_power_loss(self):
        self.upload()
        tx = dict(tv.prepare(), services=[], selected=True)
        tv.save(tv.JOURNAL, tx)
        tv.apply(tx)
        tv.save(tv.ACTIVE, tx["manifest"])
        tv.recover()
        tv.recover()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")
        self.assert_user()

    def test_unowned_paths(self):
        for name in (
            "package/../photos",
            "package/app/../../x",
            "support/spotify-client.json",
            "hooks/unrelated",
            "airplay/python",
            "package//extra",
            "package/appinfo.json",
        ):
            with self.assertRaises((RuntimeError, ValueError)):
                tv.target(name)
        (tv.APP / "assets").symlink_to(tv.DATA, target_is_directory=True)
        with self.assertRaises(RuntimeError):
            self.upload()

    def test_standby_is_not_screen_off_or_saver(self):
        for state in ("Active", "Screen Off", "Screen Saver", "", "Unknown"):
            with patch.object(tv, "luna", return_value={"state": state}):
                self.assertFalse(tv.in_standby())
        with patch.object(tv, "luna", return_value={"state": "Active Standby"}):
            self.assertTrue(tv.in_standby())

    def queue(self):
        self.upload()
        tx = tv.read(tv.PENDING)
        tx["standby"] = True
        tv.save(tv.PENDING, tx)

    def test_wake_during_preparation(self):
        self.queue()
        with patch.object(tv, "standby_ready", side_effect=[True, False]):
            self.assertEqual(tv.activate(b"manager", standby=True), {"deferred": True})
        tv.stop_services.assert_not_called()
        tv.present.assert_not_called()
        self.assertTrue(tv.PENDING.exists())
        self.assertFalse(tv.JOURNAL.exists())

    def test_standby_waits_for_real_frame(self):
        self.queue()
        with patch.object(tv, "standby_ready", return_value=True):
            tv.activate(b"manager", standby=True)
        tv.stop_launcher.assert_not_called()
        tv.present.assert_not_called()
        self.assertTrue(tv.read(tv.JOURNAL)["trial"])
        self.assertFalse(tv.ACTIVE.exists())
        (tv.STATE / "presented").touch()
        with patch.object(tv, "running", return_value=True):
            tv.confirm_trial()
        self.assertEqual(tv.read(tv.ACTIVE)["build"], "new")
        self.assert_user()

    def test_failed_trial(self):
        self.queue()
        with patch.object(tv, "standby_ready", return_value=True):
            tv.activate(b"manager", standby=True)
        with patch.object(tv, "wait_for", side_effect=RuntimeError("missing frame")):
            with self.assertRaises(RuntimeError):
                tv.confirm_trial()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")
        self.assert_user()

    def test_partial_apply(self):
        self.upload()
        tx = dict(tv.prepare(), services=[], selected=True)
        tv.save(tv.JOURNAL, tx)
        tv.atomic(tv.APP / "app/main.qml", b"updated")
        tv.recover()
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"existing")
        self.assert_user()

    def test_uninstall_requires_explicit_erase(self):
        with self.assertRaisesRegex(RuntimeError, "Confirm removal"):
            tv.dispatch({"action": "uninstall"}, None, b"")
        self.assert_user()

    def test_uninstall_erases_suite_data(self):
        for tree in (*tv.PRIVATE_TREES, tv.CACHE):
            tv.atomic(tree / "nested/test", b"data")
        tv.atomic(tv.DATA / "custom/icons/app.png", b"icon")
        tv.atomic(tv.DATA / "screensaver/aerials/a.mov", b"video")
        tv.atomic(tv.DATA / "backups/test.tvossuite", b"export")
        tv.atomic(self.root / "external/file", b"original")
        (tv.DATA / "linked").symlink_to(self.root / "external", target_is_directory=True)
        self.upload()
        tv.activate(b"manager")
        tv.restore_home.return_value = {"home": "lg", "selection": "lg"}

        def call(method, **params):
            if method.endswith("/remove"):
                (tv.APP / "appinfo.json").unlink()
            return {}

        with (
            patch.object(tv, "luna", side_effect=call),
            patch.object(tv, "foreground", return_value="lg"),
            patch.object(tv, "run"),
        ):
            self.assertTrue(tv.uninstall()["uninstalled"])
        self.assertFalse(any((tv.INIT / name).exists() for name in tv.HOOKS))
        self.assertFalse(tv.ACTIVE.exists())
        for path in (
            *tv.PRIVATE_TREES,
            tv.CACHE,
            tv.DATA / "custom",
            tv.DATA / "companion",
            tv.DATA / "screensaver/aerials",
            tv.DATA / "linked",
        ):
            self.assertFalse(path.exists())
        self.assertEqual((self.root / "external/file").read_bytes(), b"original")
        self.assertEqual((tv.DATA / "screensaver/photos/family.jpg").read_bytes(), b"user")
        self.assertEqual((tv.DATA / "backups/test.tvossuite").read_bytes(), b"export")

    def test_uninstall_retries_after_package_removal(self):
        self.upload()
        tv.activate(b"manager")
        tv.SELECTION.unlink()
        tv.restore_home.return_value = {"home": "lg", "selection": "lg"}
        role = tv.registration_files()[-1]
        tv.save(role, {"appId": tv.ID})
        tv.save(tv.STATE / "registration.json", {"roles.d/" + role.name: tv.checksum(role)})
        journal = tv.DATA / "airplay-restore.json"
        tv.save(journal, {"mute": {}})
        tv.save(tv.AIRPLAY / "component.json", {"id": "airplay", "format": 1})
        tv.atomic(tv.AIRPLAY / "adapter/bridge.py", b"# stub")

        def call(method, **params):
            if method.endswith("/remove"):
                (tv.APP / "appinfo.json").unlink()
                tv.save(role, {"changed": True})

        with patch.object(tv, "luna", side_effect=call), patch.object(tv, "foreground", return_value="lg"), patch.object(tv, "run"):
            with self.assertRaisesRegex(RuntimeError, "restoration pending"):
                tv.uninstall()
            self.assertTrue(journal.exists() and (tv.APP / "appinfo.json").exists())
            journal.unlink()
            with self.assertRaisesRegex(RuntimeError, "Unexpected registration"):
                tv.uninstall()
            self.assertTrue(role.exists())
            self.assertFalse((tv.APP / "appinfo.json").exists())
            tv.save(role, {"appId": tv.ID})
            self.assertTrue(tv.uninstall()["uninstalled"])
        self.assertFalse(role.exists() or (tv.STATE / "uninstall.json").exists())

    def test_uninstall_requires_restored_home(self):
        self.upload()
        tv.activate(b"manager")
        tv.restore_home.return_value = {"home": tv.ID, "selection": tv.ID}
        with self.assertRaises(RuntimeError):
            tv.uninstall()
        self.assert_user()


if __name__ == "__main__":
    unittest.main()
