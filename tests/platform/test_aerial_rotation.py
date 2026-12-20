import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

SCREENSAVERS = Path(__file__).resolve().parents[2] / "app/screensaver/aerials"
sys.path.insert(0, str(SCREENSAVERS))
import download


class Movie(io.BytesIO):
    def __init__(self, size, received=None):
        super().__init__(b"\x00\x00\x00\x14ftyp" + bytes((received or size) - 8))
        self.headers = {"Content-Length": str(size)}


class AerialRotation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)
        self.catalog = SCREENSAVERS / "catalog.json"
        self.first, self.second, self.third, self.manual = [
            item["id"] for item in json.loads(self.catalog.read_text("utf-8"))[:4]
        ]
        self.movie = self.directory / (self.manual + ".mov")
        self.movie.write_bytes(b"manual")
        limits = patch.multiple(download, AUTO_LIMIT=512, STAGE_LIMIT=256, AUTO_RESERVE=0)
        limits.start()
        self.addCleanup(limits.stop)

    def run_job(self, job):
        download.run(job, "1720000000000", self.catalog, self.directory)
        return json.loads((self.directory / (job + ".json")).read_text("utf-8"))

    def stage(self, asset, size=256, received=None):
        with patch.object(download, "open_asset", return_value=Movie(size, received)) as request:
            state = self.run_job("stage-" + asset)["state"]
            request.assert_called_once()
            return state

    def publish(self, asset, victim=""):
        return self.run_job("publish-" + asset + ("--" + victim if victim else ""))

    def fill(self):
        for asset in (self.first, self.second):
            self.assertEqual(self.stage(asset), "ready")
            self.assertEqual(self.publish(asset)["state"], "ready")

    def test_replaces_one_auto_entry_and_preserves_manual_data(self):
        self.fill()
        self.assertEqual(self.stage(self.third), "ready")
        self.assertEqual(self.publish(self.third)["state"], "skipped")
        self.assertEqual(self.stage(self.third), "ready")
        result = self.publish(self.third, self.first)
        self.assertEqual(result["automatic"], {self.second: 256, self.third: 256})
        self.assertEqual({path.stem for path in (self.directory / "auto").glob("*.mov")},
                         {self.second, self.third})
        self.assertEqual(self.movie.read_bytes(), b"manual")
        self.assertFalse(list(self.directory.glob(".rotation-*.part")))

    def test_size_download_and_publication_failures_keep_the_index(self):
        self.fill()
        self.assertEqual(self.stage(self.third, size=257), "skipped")
        with patch.object(download.shutil, "disk_usage", return_value=type("Usage", (), {"free": 255})()):
            self.assertEqual(self.stage(self.third), "skipped")
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.stage(self.third, received=100)
        self.assertFalse(list(self.directory.glob(".rotation-*.part")))
        self.assertEqual(self.stage(self.third), "ready")
        real_write = download.write_json

        def fail_commit(path, value):
            if path.name == "rotation.json":
                raise OSError("test commit failure")
            real_write(path, value)

        with patch.object(download, "write_json", side_effect=fail_commit):
            with self.assertRaisesRegex(OSError, "commit failure"):
                self.publish(self.third, self.first)
        self.assertEqual(download.automatic_library(self.directory), {self.first: 256, self.second: 256})
        self.assertFalse((self.directory / "auto" / (self.third + ".mov")).exists())
        self.assertTrue(self.movie.exists())

    def test_recovers_orphans_and_cleans_both_libraries_on_remove_all(self):
        self.fill()
        orphan = self.directory / "auto" / (self.third + ".mov")
        orphan.write_bytes(b"unfinished")
        self.assertEqual(self.run_job("discard-stage")["state"], "ready")
        self.assertFalse(orphan.exists())
        self.assertEqual(self.stage(self.third), "ready")
        self.assertEqual(self.run_job("remove-all")["automatic"], {})
        self.assertFalse(list((self.directory / "auto").glob("*.mov")))
        self.assertFalse(list(self.directory.glob(".rotation-*.part")))
        self.assertFalse(self.movie.exists())

    def test_cancels_stream_without_publishing_and_allows_retry(self):
        self.fill()
        directory, catalog = self.directory, self.catalog
        token = "1720000000000"

        class InterruptedMovie(Movie):
            def read1(self, size):
                self.assert_interrupted_during_transfer()
                download.run("cancel", token, catalog, directory)
                return super().read1(size)

            @staticmethod
            def assert_interrupted_during_transfer():
                if not list(directory.glob(".download-*.part")):
                    raise AssertionError("Expected a download in progress")

        with patch.object(download, "open_asset", return_value=InterruptedMovie(64)):
            self.assertEqual(self.run_job(self.third)["state"], "cancelled")
        self.assertFalse(list(directory.glob(".download-*.part")))
        self.assertFalse((directory / (self.third + ".mov")).exists())
        with patch.object(download, "open_asset", return_value=Movie(64)):
            self.assertEqual(self.run_job(self.third)["state"], "ready")
        self.assertEqual(download.automatic_library(directory), {self.first: 256, self.second: 256})

    def test_cancelled_auto_publication_retains_existing_clips(self):
        self.fill()
        self.assertEqual(self.stage(self.third), "ready")
        download.run("cancel", "1720000000000", self.catalog, self.directory)
        result = self.publish(self.third, self.first)
        self.assertEqual(result["state"], "cancelled")
        self.assertEqual(result["automatic"], {self.first: 256, self.second: 256})
        self.assertFalse(list(self.directory.glob(".rotation-*.part")))


if __name__ == "__main__":
    unittest.main()
