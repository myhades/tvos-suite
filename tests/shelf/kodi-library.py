from contextlib import closing
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/shelf"))
import kodi
import kodi_play


class KodiLibrary(unittest.TestCase):
    def test_mixed_dates_personal_media_and_play_target(self):
        with tempfile.TemporaryDirectory() as directory:
            profile = Path(directory)
            databases = profile / "Database"
            databases.mkdir()
            with closing(sqlite3.connect(databases / "MyVideos150.db")) as db:
                db.executescript("""
                    CREATE TABLE movie(idMovie,idFile,c00);
                    CREATE TABLE tvshow(idShow,c00);
                    CREATE TABLE episode(idEpisode,idFile,idShow,c12,c13);
                    CREATE TABLE files(idFile,strFilename,lastPlayed,dateAdded);
                    CREATE TABLE bookmark(idFile,type,timeInSeconds,totalTimeInSeconds);
                    CREATE TABLE art(media_type,media_id,type,url);
                    CREATE TABLE uniqueid(media_type,media_id,type,value);
                    INSERT INTO movie VALUES (1,11,'Movie'),(2,12,'Personal video');
                    INSERT INTO tvshow VALUES (1,'Series');
                    INSERT INTO episode VALUES (3,13,1,1,1),(4,14,1,1,2);
                    INSERT INTO files VALUES (11,'film','2026-02-01','2026-03-01'),
                        (12,'personal','2026-12-01','2026-12-01'),
                        (13,'one','2026-04-01','2026-01-01'), (14,'two','2026-01-01','2026-02-01');
                    INSERT INTO bookmark SELECT idFile,1,20,100 FROM files;
                    INSERT INTO art VALUES ('movie',1,'poster','a'),('movie',2,'poster','b'),('tvshow',1,'poster','c');
                    INSERT INTO uniqueid VALUES ('movie',1,'imdb','tt1234567'),('tvshow',1,'tvdb','123');
                """)
            with closing(sqlite3.connect(databases / "plex.db")) as db:
                db.executescript("""
                    CREATE TABLE sections(section_id,plex_type);
                    CREATE TABLE movie(plex_id,kodi_id,section_id,plex_guid);
                    CREATE TABLE show(plex_id,kodi_id,section_id,plex_guid);
                    INSERT INTO sections VALUES (2,'movie');
                    INSERT INTO movie VALUES (12,2,2,'tv.plex.agents.none://12');
                """)
            with patch.object(kodi, "poster_bytes", return_value=b"\xff\xd8\xffphoto"):
                resume, added = kodi.kodi_shelf(profile=profile)["sections"]
            self.assertEqual([resume["titleKey"], added["titleKey"]], ["Continue Watching", "Recently Added"])
            self.assertEqual([i["name"] for i in resume["items"]], ["Series · S1 E1", "Movie"])
            self.assertEqual([i["name"] for i in added["items"]], ["Movie", "Series · S1 E2"])
            first = resume["items"][0]["playAction"]
            second = added["items"][1]["playAction"]
            self.assertEqual((first["kind"], first["id"], first["resume"]), ("episode", 3, True))
            self.assertEqual((second["id"], second["resume"]), (4, False))
            kodi_play.validate(first, profile)
            with self.assertRaises(ValueError):
                kodi_play.validate(dict(first, id=4), profile)


if __name__ == "__main__":
    unittest.main()
