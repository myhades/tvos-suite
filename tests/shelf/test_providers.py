"""Provider response, ordering and snapshot lifecycle checks; no device or credentials required."""
import importlib.util
import sys
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/shelf"))
import provider_spotify
import provider_webos

spec = importlib.util.spec_from_file_location("providers", Path(__file__).resolve().parents[2] / "app/shelf/providers.py")
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)


class Providers(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.library = Path(tmp.name)
        self.rules = self.library / "apps/app/adapter.json"
        self.rules.parent.mkdir(parents=True)
        defaults = patch.object(p.adapters, "DEFAULTS", {})
        defaults.start()
        self.addCleanup(defaults.stop)
        stub = patch.object(p, "LIBRARY", Path(tmp.name))
        stub.start()
        self.addCleanup(stub.stop)

    def test_user_rules(self):
        with tempfile.TemporaryDirectory() as d, patch.object(p.os, "chown", create=True):
            root = Path(d)
            assets = self.rules.parent
            (assets / "poster.png").write_bytes(b"poster")
            (assets / "data.json").write_text('{"rows":[{"key":1,"art":"poster.png"}]}')
            definition = {"request":{"file":"data.json"}, "mapping":{"items":"rows","id":"key","artwork":{"poster":"art"}}}
            shared = self.library / "converters/demo.json"
            shared.parent.mkdir()
            shared.write_text(json.dumps(definition))
            (assets / "converter.json").write_text(json.dumps(definition))
            for layout, name in (("carousel","local"),("sectioned","user:demo"),("inset","local")):
                spec = {"source":{"converter":name},"presentation":{"layout":layout}}
                self.rules.write_text(json.dumps(spec))
                p.publish(root)
                feed = json.loads((root / "shelf-content.json").read_text())["apps"]["app"]
                self.assertEqual(feed["kind"], layout)
                row = feed.get("sections", [feed])[0]["items"][0]
                self.assertTrue(row["card"].startswith((assets / "poster.png").as_uri()+"?v="))
                self.assertEqual(row["shape"], "poster")
            (assets / "poster.png").unlink()
            p.publish(root)
            self.assertEqual(json.loads((root / "shelf-content.json").read_text())["apps"]["app"]["sections"], [])
            with self.assertRaises(ValueError):
                p.adapters.validate_upload("apps/app/adapter.json", {"source":{"converter":"static","file":"../a.json"}})

    def test_mapped_actions_sort_and_fallback(self):
        definition = {"request": {"url": "https://example.org/items"}, "mapping": {
            "items": "results", "id": "key", "title": "title", "release_date": "published",
            "artwork": {"poster": "image"}, "play_target": "links.play", "display_target": "links.info"}}
        p.adapters.validate_converter(definition)
        image = "https://example.org/a.jpg"
        rows = [{"key": 0, "title": "No poster", "published": "2026-01-01"},
                {"key": 1, "image": image, "published": "2025-01-02"},
                {"key": 2, "image": image, "published": "2025-04-03T12:00:00Z",
                 "links": {"play": "watch/2", "info": "info/2"}},
                {"key": 3, "image": image, "published": "2018-03-01"}]
        source = {"converter": "local"}
        view = {"sort": {"by": "release_date", "order": "desc"}, "limit": 1,
                "filter": {"min_year": 2020, "require": ["poster"]}}
        rule = {"source": source, "fallback": {"converter": "webos"}, "presentation": view}
        p.adapters.validate_adapter(rule)
        def resolve(data=None):
            return p.render(self.library, "app", [dict(source, definition=definition), rule["fallback"]],
                            view, lambda spec: {"source":"webos","items":[{"id":"backup","year":2024,"card":"local"}]},
                            lambda url: {"results": rows}, data)
        item, = resolve()["items"]
        self.assertEqual(item["playAction"], {"contentTarget": "watch/2"})
        self.assertEqual(item["displayAction"], {"contentTarget": "info/2"})
        with patch.object(p, "cache_images", return_value={}):
            self.assertEqual(resolve(self.library)["source"], "webos")
        rows[:] = rows[:1]
        view.clear()
        self.assertEqual(resolve()["source"], "webos")
        for bad in [{"filter": {"require": ["invalid"]}}, {"sort": {"by": "year","order": "bad"}}]:
            with self.assertRaises(ValueError):
                p.adapters.validate_adapter(dict(rule, presentation=bad))

    def test_adapter_override(self):
        default = {"source":{"converter":"webos","enrichment":"tmdb"},"presentation":{"layout":"carousel"}}
        with patch.object(p.adapters,"DEFAULTS",{"app":default}):
            def render():
                rule = p.adapters.load(self.library)["app"]
                return p.render(self.library,"app",p.prepare(self.library,"app",rule),rule.get("presentation",{}),
                                lambda s: {"items":[{"id":"a","name":"A","card":"card"}]}, None)
            self.assertTrue(render()["matchFilms"])
            self.rules.write_text('{"source":{"converter":"webos"},"presentation":{"layout":"inset"}}')
            self.assertNotIn("matchFilms", render())
            self.assertEqual(render()["kind"], "inset")
            self.rules.write_text('{"enabled":false}')
            self.assertTrue(render()["disabled"])
            self.rules.write_text('{"source":{"converter":"user:missing"},"fallback":{"converter":"webos"}}')
            self.assertEqual(render()["items"][0]["id"], "a")
            self.rules.unlink()
            self.assertTrue(render()["matchFilms"])

    def test_changed_files_only_refresh_consumers(self):
        rules = {"a": {"source": {"converter": "webos"}},
                 "b": {"source": {"converter": "webos"}, "fallback": {"converter": "user:shared"}},
                 "c": {"source": {"converter": "user:shared"}, "fallback": {"converter": "webos"}}}
        with patch.object(p.adapters, "DEFAULTS", rules), patch.object(p.os, "chown", create=True), \
                patch.object(p, "read_custom", return_value={"items": [{"id": "test", "card": "test.png"}]}) as read:
            p.publish(self.library)
            self.assertEqual(read.call_count, 3)
            read.reset_mock()
            p.publish(self.library, {"apps/a/content.json"})
            self.assertEqual([call.args[0] for call in read.call_args_list], ["a"])
            read.reset_mock()
            p.publish(self.library, {"converters/shared.json"})
            self.assertEqual([call.args[0] for call in read.call_args_list], ["b", "c"])

    def test_apple_artwork_and_presentation(self):
        rows = [{"id": "test", "poster": "https://example.org/still.jpg", "name": "Title",
                 "overview": "", "logo": "https://example.org/title.png"}]
        with patch.object(provider_webos, "media_locale", return_value=("DE", "de")), \
                patch("provider_apple.catalog", return_value=rows) as catalog:
            raw = p.read_custom("example", {"converter": "apple_tv"}, self.library)
            catalog.assert_called_once_with("DE", "de")
        self.assertEqual(raw["items"][0]["backdrop"], rows[0]["poster"])
        self.assertNotIn("preview", raw["items"][0])
        raw["items"][0].update(preview="clip", groupId="one")
        raw["items"].append({"id": "other", "groupId": "two"})
        view = {"layout": "sectioned", "video": False, "shape": "poster",
                "sections": [{"collection": "two", "shape": "square"}, {"collection": "one"}]}
        result = p.adapters.project(raw, view)["sections"]
        self.assertEqual([g["items"][0]["shape"] for g in result], ["square", "poster"])
        self.assertNotIn("preview", result[1]["items"][0])
        self.assertIn("preview", raw["items"][0])

    def test_native(self):
        rows = [{"type": "title", "titleText": "header"}]
        for i, group in enumerate(["A", "B", "A"]):
            rows.append({"type": "content", "category": group, "contentId": str(i), "titleText": str(i),
                         "image": {"url": "card"}, "catalog": '{"release_year":2025}',
                         "onClick": {"targetAppId": "netflix", "contentId": "action-" + str(i)}})
        items = provider_webos.native_feed("netflix", rows)["items"]
        self.assertEqual([i["id"] for i in items], ["0","1","2"])
        self.assertEqual(items[0]["displayAction"], {"contentTarget": "action-0"})
        groups = p.adapters.project(provider_webos.native_feed("amazon", rows), {"layout":"sectioned"})["sections"]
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
            feed = provider_spotify.spotify_shelf("test", p.http_json)
        self.assertEqual(get.call_count, 3)
        self.assertEqual(feed["mediaType"], "music")
        self.assertEqual([(g["id"], len(g["items"])) for g in feed["sections"]],
                         [("recent-albums", 1), ("saved-albums", 8), ("playlists", 1)])
        item = feed["sections"][2]["items"][0]
        self.assertEqual((item["shape"], item["displayAction"]), ("square", {"contentTarget":"spotify:playlist:mix"}))
        self.assertNotIn("playAction", item)
        with patch.object(p, "http_json", return_value={"items": []}):
            self.assertEqual(provider_spotify.spotify_shelf("test", p.http_json)["sections"], [])

    def test_spotify_offline_week(self):
        app = "spotify-beehive"
        with tempfile.TemporaryDirectory() as d, \
                patch.object(p.os, "chown", create=True), patch.object(p.time, "time") as clock, \
                patch.object(p, "read_custom") as read, patch.object(p, "urlopen") as request:
            root = Path(d)
            rules = self.library / "apps" / app / "adapter.json"
            rules.parent.mkdir()
            rules.write_text('{"source":{"converter":"spotify"}}')
            (root / "spotify-session.json").write_text("{}")
            def refresh(age):
                clock.return_value = 1000000 + age
                p.publish(root)
                return json.loads((root / "shelf-content.json").read_text())
            read.return_value = {"kind": "sectioned", "source":"custom", "sections": [
                {"items": [{"id":"a", "card": "https://example.org/a"}]}]}
            response = request.return_value.__enter__.return_value
            response.headers = {}
            response.read.return_value = b"\xff\xd8\xfftest"
            first = refresh(0)
            cover, = (root / "spotify-covers").iterdir()
            self.assertEqual(first["apps"][app]["sections"][0]["items"][0]["card"], cover.as_uri())
            read.return_value = {"kind": "sectioned", "source":"custom", "sections": []}
            self.assertEqual(refresh(5000), first)
            read.side_effect = OSError()
            self.assertEqual(refresh(6 * 86400), first)
            read.side_effect = HTTPError("", 401, "expired", {}, None)
            self.assertEqual(refresh(7 * 86400), first)
            self.assertTrue(cover.exists())
            self.assertEqual(refresh(7 * 86400 + 1)["apps"][app]["sections"], [])
            self.assertFalse(cover.exists())

    def test_retention_rules(self):
        for hours in (0, 721, True, 2.5, "24", None):
            with self.assertRaises(ValueError):
                p.adapters.validate_upload("apps/app/adapter.json", {"source":{"converter":"webos"},
                                                                 "cache":{"retention_hours":hours}})

    def test_cache_expiration(self):
        for hours in (1,2,24,37,72,168,720):
            with self.subTest(hours=hours), tempfile.TemporaryDirectory() as d, \
                    patch.object(p.os, "chown", create=True), patch.object(p.time, "time") as clock, \
                    patch.object(p, "read_native") as read, patch.object(p, "urlopen") as request:
                root = Path(d)
                response = request.return_value.__enter__.return_value
                response.headers = {}
                response.read.return_value = b"\xff\xd8\xfftest"
                self.rules.write_text(json.dumps({"source":{"converter":"webos"}, "cache":{"retention_hours":hours}}))
                p.update_cache(root, {"images":["w1280/example.jpg","../invalid"]})
                self.assertEqual(len(json.loads((root / "shelf-images.json").read_text())), 1)
                clock.return_value = 1000000
                read.return_value = {"kind":"sectioned","sections":[{"items":[{"id":"a", "card":"https://example.org/a"}]}]}
                p.publish(root)
                self.assertEqual(json.loads((root / "shelf-content.json").read_text())["apps"]["app"]["retentionHours"], hours)
                cover, = (root / "shelf-covers").iterdir()
                read.side_effect = OSError()
                clock.return_value += hours * 3600
                p.publish(root)
                self.assertTrue(cover.exists())
                clock.return_value += 1
                p.publish(root)
                self.assertFalse(cover.exists())

    def test_snapshot(self):
        with tempfile.TemporaryDirectory() as d, patch.object(p.os,"chown",create=True):
            root = Path(d)
            self.rules.write_text('{"source":{"converter":"webos"}}')
            path = root / "shelf-content.json"
            def read(): return json.loads(path.read_text())["apps"]["app"]
            initial = {"kind":"sectioned","sections":[{"id":"a","items":[{"id":"one","card":"one.jpg"}]}]}
            with patch.object(p, "read_native", return_value=initial): p.publish(root)
            with patch.object(p, "read_native", side_effect=OSError()): p.publish(root)
            self.assertEqual(read(), initial)
            empty = {"kind":"sectioned","sections":[]}
            with patch.object(p, "read_native", return_value=empty): p.publish(root)
            self.assertEqual(read(), empty)
            self.rules.write_text('{"source":{"converter":"json","url":"https://example.org"}}')
            remote = {"sections":[{"id":"a","items":[{"id":"one","card":"https://example.org/one.jpg"}]}]}
            with patch.object(p, "http_json", return_value=remote), \
                    patch.object(p, "cache_images", return_value={"https://example.org/one.jpg":"one.jpg"}):
                p.publish(root)
            with patch.object(p, "http_json", side_effect=HTTPError("",401,"unauthorized",{},None)): p.publish(root)
            self.assertEqual(read()["sections"], initial["sections"])
            self.rules.write_text('{"source":{"converter":"json","url":"https://other.example.org"}}')
            with patch.object(p, "http_json", side_effect=OSError()): p.publish(root)
            self.assertEqual(read(), empty)


if __name__ == "__main__":
    unittest.main()
