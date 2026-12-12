"""Provider response, ordering and snapshot lifecycle checks; no device or credentials required."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

spec = importlib.util.spec_from_file_location("providers", Path(__file__).resolve().parents[2] / "app/shelf/providers.py")
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)


class Providers(unittest.TestCase):
    def test_native(self):
        rows = [{"type": "title", "titleText": "header"}]
        for i, group in enumerate(["A", "B", "A"]):
            rows.append({"type": "content", "category": group, "contentId": str(i), "titleText": str(i),
                         "image": {"url": "card"}, "catalog": '{"release_year":2025}',
                         "onClick": {"targetAppId": "netflix", "contentId": "action-" + str(i)}})
        items = p.native_feed("netflix", rows)["items"]
        self.assertEqual([i["id"] for i in items], ["0","1","2"])
        self.assertEqual(items[0]["displayAction"], {"contentTarget": "action-0"})
        groups = p.native_feed("amazon", rows)["sections"]
        self.assertEqual([g["title"] for g in groups], ["A","B"])
        self.assertEqual([it["id"] for it in groups[0]["items"]], ["0","2"])
        self.assertEqual(groups[0]["items"][0]["year"], 2025)
        self.assertNotIn("displayAction", groups[0]["items"][0])

    def test_spotify(self):
        def obj(kind, id):
            return {"uri": f"spotify:{kind}:{id}", "name": id, "images": [{"url": "https://example.org/" + id}]}
        album = obj("album", "a")
        recent = {"items": [None, {"track": None}, {"track": {"album": album}}] * 2}
        saved = {"items": [{"album": dict(album, images=[])}] + [{"album": obj("album", str(i))} for i in range(12)]}
        playlists = {"items": [None, obj("playlist", "mix")]}
        with patch.object(p, "http_json", side_effect=[recent, saved, playlists]) as get:
            feed = p.spotify_shelf("test")
        self.assertEqual(get.call_count, 3)
        self.assertEqual(feed["mediaType"], "music")
        self.assertEqual([(g["id"], len(g["items"])) for g in feed["sections"]],
                         [("recent-albums", 1), ("saved-albums", 8), ("playlists", 1)])
        item = feed["sections"][2]["items"][0]
        self.assertEqual((item["shape"], item["displayAction"]), ("square", {"contentTarget":"spotify:playlist:mix"}))
        self.assertNotIn("playAction", item)
        with patch.object(p, "http_json", return_value={"items": []}):
            self.assertEqual(p.spotify_shelf("test")["sections"], [])

    def test_snapshot(self):
        with tempfile.TemporaryDirectory() as d, patch.object(p, "NATIVE", {"app":"sectioned"}), patch.object(p.os,"chown",create=True):
            root = Path(d)
            path = root / "shelf-content.json"
            def read(): return json.loads(path.read_text())["apps"]["app"]
            initial = {"kind":"sectioned","sections":[{"id":"a","items":[{"id":"one"}]}]}
            with patch.object(p, "read_native", return_value=initial): p.publish(root)
            with patch.object(p, "read_native", side_effect=OSError()): p.publish(root)
            self.assertEqual(read(), initial)
            empty = {"kind":"sectioned","sections":[]}
            with patch.object(p, "read_native", return_value=empty): p.publish(root)
            self.assertEqual(read(), empty)
            (root / "shelf-providers.json").write_text('{"app":{"type":"json","url":"https://example.org"}}')
            with patch.object(p, "read_custom", return_value=initial): p.publish(root)
            with patch.object(p, "read_custom", side_effect=HTTPError("",401,"unauthorized",{},None)): p.publish(root)
            self.assertEqual(read(), empty)


if __name__ == "__main__":
    unittest.main()
