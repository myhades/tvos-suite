"""Local analytics storage and consent boundaries. No network or TV needed."""
from datetime import date, timedelta
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos"))
import diagnostics as stats
from maintenance import user_data, analytics_upload as upload


class JournalTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "data.sqlite"
        self.db = sqlite3.connect(self.path)
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)")
        self.consent("limited", 1)
        self.journal = stats.Journal(self.path)

    def consent(self, mode, epoch):
        with self.db:
            self.assertEqual(user_data.set_analytics(self.db, mode), epoch)

    def files(self):
        return user_data.analytics_files(user_data.analytics_directory(self.db))

    def events(self):
        return [json.loads(line) for path in self.files() for line in path.read_bytes().splitlines()]

    def test_standby_only_launches_for_due_reports(self):
        path = self.path.parent / "Databases" / "test.sqlite"
        path.parent.mkdir()
        with patch.object(user_data,"DB",path), sqlite3.connect(path) as db:
            self.addCleanup(db.close)
            db.execute("CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)")
            user_data.set_analytics(db,"limited")
            stats.append(db,date.today(),[dict(event="rapidRestart")])
            db.commit()
            self.assertFalse(upload.ready())
            stats.append(db,date.today()-timedelta(days=1),[dict(event="rapidRestart")])
            self.assertTrue(upload.ready())
            upload.upload(db,lambda b,c: 503)
            self.assertFalse(upload.ready())
            user_data.set_analytics(db,"off")
            db.commit()
            self.assertFalse(upload.ready())

    def test_delivery_window_redaction_retry_and_dedup(self):
        today = date.today()
        sample = dict(event="open/stall", app="Private", time=123, reason="timeout",
                      durationBucketMs=126, modelName="Private", version="0.2.0", sdkMajor="10")
        for age in (8,1,0):
            stats.append(self.db,today-timedelta(days=age),[sample,sample,{"event":"home"}])
        sent = []
        def offline(body, current):
            self.assertTrue(current())
            sent.append(body)
            raise TimeoutError()
        with patch.object(upload.time,"time",return_value=upload.time.time()):
            upload.upload(self.db, offline)
            upload.upload(self.db, offline)
        self.assertEqual(len(sent),1)
        self.assertEqual(json.loads(sent[0])["rows"],[dict(event="open/stall", reason="timeout",
            durationBucketMs=250, version="0.2.0",sdkMajor="10",occurrences=2)])
        with patch.object(upload.time,"time",return_value=upload.time.time()+901):
            upload.upload(self.db,lambda body,check: sent.append(body) or 204)
        upload.upload(self.db,offline)
        self.assertEqual(sent,[sent[0]]*2)
        self.assertEqual(len(self.files()),3)

    def test_full_chunks_and_consent_during_delivery(self):
        self.consent("full",2)
        day = date.today()-timedelta(days=1)
        sample = dict(event="open",app="App",time=123,secret="Private")
        stats.append(self.db,day,[sample]*1300)
        reports = []
        for _ in range(3):
            upload.upload(self.db,lambda b,c: reports.append(json.loads(b)) or 204)
        self.assertEqual([len(r["rows"]) for r in reports],[1024,276])
        self.assertNotEqual(reports[0]["id"],reports[1]["id"])
        self.assertEqual(reports[0]["rows"][0],dict(event="open",app="App",time=123))
        stats.append(self.db,day-timedelta(days=1),[sample])
        def switch(body,current):
            self.consent("limited",3)
            self.assertFalse(current())
            return 503
        upload.upload(self.db,switch)
        self.assertIsNone(self.db.execute("SELECT v FROM kv WHERE k='analyticsUpload'").fetchone())
        stats.append(self.db,day,[dict(event="rapidRestart")])
        upload.upload(self.db,lambda b,c: 429)
        self.consent("off",4)
        upload.upload(self.db,lambda b,c: self.fail())
        self.assertFalse(self.files())

    def test_manage_logs(self):
        today = date.today()
        yesterday = today - timedelta(days=1)
        with self.db:
            stats.append(self.db, yesterday, [{"event":"home/failure"}])
            stats.append(self.db, today, [{"event":"open/failure"}])
        listing = self.journal.manage({"action":"list"})
        self.assertEqual(listing["files"], [str(today)+".jsonl",str(yesterday)+".jsonl"])
        self.assertEqual(listing["sizes"], {p.name:p.stat().st_size for p in self.files()})
        self.assertEqual(Path(listing["directory"]), self.files()[0].parent)
        self.assertIsNone(self.journal.manage({"action":"delete","file":"../data.sqlite"}))
        self.assertEqual(len(self.files()), 2)
        result = self.journal.manage({"action":"delete","file":listing["files"][0]})
        self.assertEqual(result["files"], listing["files"][1:])
        self.assertFalse(self.journal.receive(dict(scope="limited",epoch=1,events=[dict(event="home/failure")])))
        self.assertEqual(len(self.files()), 1)
        self.assertTrue(self.journal.receive(dict(scope="limited",epoch=result["epoch"],events=[dict(event="open/failure")])))
        self.assertEqual(len(self.files()), 2)
        cleared = self.journal.manage({"action":"clear"})
        self.assertEqual(cleared["files"], [])
        self.assertFalse(self.files())
        packet = dict(scope="limited", epoch=result["epoch"], events=[dict(event="open/failure")])
        self.assertFalse(self.journal.receive(packet))
        self.assertTrue(self.journal.receive(dict(packet, epoch=cleared["epoch"])))
        self.assertEqual(len(self.files()), 1)
        self.assertTrue(self.journal.manage({"action":"mode","mode":"off"}))
        self.assertFalse(self.files())

    def test_scopes_and_late_writer(self):
        event = dict(event="open/failure", app="Example", time=123, reason="code42", errorText="secret",
                     frames=44, payload={"url":"secret"}, durationBucketMs=277, media=True)
        packet = dict(scope="limited", epoch=1, events=[event, dict(event="open/icon"), dict(event="secret")])
        self.assertTrue(self.journal.receive(packet))
        self.assertEqual(self.events(), [dict(event="open/failure", reason="code42", durationBucketMs=500)])
        self.consent("full", 2)
        packet.update(scope="full", epoch=2)
        self.assertTrue(self.journal.receive(packet))
        self.assertEqual(self.events()[0]["app"], "Example")
        self.assertNotIn("secret", str(self.events()))
        self.consent("off", 3)
        self.assertFalse(self.journal.receive(packet))
        self.consent("full", 4)
        self.assertFalse(self.journal.receive(packet))
        # Simulate opting out while a background probe is still running.
        with patch.object(self.journal, "health", side_effect=lambda *a: self.consent("off", 5) or []):
            self.assertFalse(self.journal.receive(dict(packet, epoch=4, probe=True)))
        self.assertFalse(self.files())

    def test_days_and_setup(self):
        start = date(2026, 12, 4)
        for day in range(65):
            stats.append(self.db, start + timedelta(days=day), [{"event":"home","value":day}])
        self.assertEqual([r["value"] for r in self.events()], list(range(35,65)))
        stats.append(self.db, start + timedelta(days=94), [])
        self.assertFalse(self.events())
        stats.append(self.db, start, [{"event":"home"}])
        with self.db:
            user_data.apply_setup(self.db, dict(language="en", region="US", useHome=False, analytics="limited"))
        self.assertFalse(self.journal.receive(dict(scope="limited",epoch=1,events=[])))
        self.assertNotIn("analyticsEpoch", user_data.settings(self.db))

    def test_busy_day_and_file_budget(self):
        with self.db:
            for n in range(128):
                stats.append(self.db, date.today(), [dict(n=n, payload="a"*900)]*128)
        data = self.events()
        self.assertGreater(data[0]["n"], 0)
        self.assertEqual(data[-1]["n"], 127)
        self.assertLessEqual(sum(p.stat().st_size for p in self.files()), stats.MAX_BYTES)

    def test_service_recovery_and_audio_redaction(self):
        worker = stats.Journal(self.path, self.path.parent)
        packet = dict(scope="limited",epoch=1,probe=True,audio=True)
        with patch.object(stats, "launcher_process", return_value=None), \
             patch.object(stats, "services", side_effect=[[("audio","failed",0,"signal")],
                                                         [("audio","active",1,"success")]]), \
             patch.object(stats, "airplay", return_value=dict(underflows=1,dropped=0,queueDeviationMs=3)):
            self.assertTrue(worker.receive(packet))
            worker.last_probe -= 300
            self.assertTrue(worker.receive(packet))
        self.assertEqual([e["event"] for e in self.events()], ["service","airplayBuffer","service"])
        self.assertFalse(any("time" in r or "underflows" in r for r in self.events()))
        self.assertEqual(self.events()[-1]["reason"], "recovered")

    def test_quiet_limited_and_repeated_starts(self):
        packet = dict(scope="limited", epoch=1, start=True, probe=True)
        for _ in range(2):
            self.assertTrue(self.journal.receive(packet))
        self.assertFalse(self.events())
        self.assertTrue(self.journal.receive(packet))
        self.assertEqual(self.events(), [{"event":"rapidRestart"}])


if __name__ == "__main__":
    unittest.main()
