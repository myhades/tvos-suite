import importlib.util
from pathlib import Path
import unittest
import tempfile
from unittest.mock import patch, call

spec = importlib.util.spec_from_file_location(
    "repair", Path(__file__).resolve().parents[2] / "app/platform/webos/qml_permissions.py"
)
repair = importlib.util.module_from_spec(spec)
spec.loader.exec_module(repair)


class PermissionsTest(unittest.TestCase):
    def test_repair_registration_only_when_needed(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(repair, "bus") as bus:
            base = Path(temp)
            for name in ("roles.d", "manifests.d", "client-permissions.d"):
                (base / name).mkdir()
            manifest = base / "manifests.d" / (repair.APP_ID + ".json")
            client = base / "client-permissions.d" / (repair.APP_ID + ".app.json")
            manifest.write_text("{}")
            client.write_text("{}")
            with patch.object(repair, "BASE", base):
                bus.side_effect = [None, RuntimeError("rejected"), None]
                with self.assertRaises(RuntimeError):
                    repair.main()
                self.assertEqual(manifest.read_text(), "{}")
                self.assertEqual(client.read_text(), "{}")
                self.assertFalse(list((base / "roles.d").iterdir()))
                bus.reset_mock(side_effect=True)
                repair.main()
                repair.main()
                self.assertEqual(
                    bus.call_args_list,
                    [call("removeOneManifest", manifest), call("addOneManifest", manifest)],
                )

    def test_add_qml_role_preserving_installer_configuration(self):
        manifest = {
            "id": repair.APP_ID,
            "version": "1.0.1",
            "roleFilesPrv": ["legacy-private"],
            "roleFilesPub": ["legacy-public"],
            "clientPermissionFiles": ["existing-clients"],
        }
        permissions = {repair.APP_ID: ["public"]}
        role, updated, clients = repair.configuration(manifest, permissions)
        self.assertEqual(role["appId"], repair.APP_ID)
        self.assertEqual(role["type"], "regular")
        self.assertEqual(role["allowedNames"], [repair.APP_ID + "-*"])
        self.assertEqual(clients[repair.APP_ID + "-*"], ["public"])
        for key, value in manifest.items():
            self.assertEqual(updated[key], value)
        self.assertEqual(permissions, {repair.APP_ID: ["public"]})
        self.assertEqual(repair.configuration(updated, clients), (role, updated, clients))


if __name__ == "__main__":
    unittest.main()
