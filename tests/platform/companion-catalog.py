"""Verify offline display across receiver restarts without a real HA account."""
import sys
from contextlib import closing
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos"))
from ha_bridge import Bridge


def receiver(directory):
    return closing(Bridge(directory, "Test", port=0, ui_port=0, bind="127.0.0.1"))


with TemporaryDirectory() as root:
    with receiver(root) as bridge:
        bridge.route(False, "POST", "/v1/pair", {}, "")
        _, result = bridge.route(False, "POST", "/v1/pair/confirm", bridge.pairing, "")
        auth = "Bearer " + result["token"]
        catalog = {"scenes": [{"id": "scene.night", "title": "Night"}], "cameras": [{
            "id": "camera.entry", "title": "Entry", "image": "private-url",
            "stream": {"url": "private-url"}, "accessories": [
                {"id": "light.hall", "title": "Hall", "type": "light", "on": True}]}]}
        assert bridge.route(False, "POST", "/v1/config", catalog, auth)[0] == 200
        assert "private-url" not in bridge.state_path.read_text()
        bridge.connected_until = 0
        assert bridge.display_catalog() == catalog

    with receiver(root) as bridge:
        _, ui = bridge.route(True, "GET", "/ui", {}, "")
        assert ui["settings"]["paired"] and not ui["settings"]["connected"]
        assert ui["catalog"]["scenes"] == catalog["scenes"]
        camera = ui["catalog"]["cameras"][0]
        assert camera["title"] == "Entry" and camera["accessories"][0]["on"] is None
        assert bridge.route(False, "GET", "/v1/actions", {}, auth)[0] == 409
        assert bridge.route(True, "POST", "/ui/scene", {"id": "scene.night"}, "")[0] == 503
        empty = {"scenes": [], "cameras": []}
        assert bridge.route(False, "POST", "/v1/config", empty, auth)[0] == 200
        assert bridge.display_catalog() == bridge.state["catalog"] == empty
        bridge.route(False, "POST", "/v1/config", catalog, auth)
        assert bridge.route(True, "POST", "/ui/unpair", {}, "")[0] == 200
        assert bridge.display_catalog() is None and "catalog" not in bridge.state
print("PASS: offline catalog, reconnect, empty catalog and unpair")
