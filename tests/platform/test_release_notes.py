import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools/release"))
import notes


class ReleaseNotes(unittest.TestCase):
    def test_channels(self):
        tags = ["screensaver-catalog", "v0.2.0", "v0.2.1-beta.2", "v0.2.1-beta.10", "v0.2.1-rc.1"]
        self.assertEqual(notes.previous_tag("v0.2.1", tags), "v0.2.0")
        self.assertEqual(notes.previous_tag("v0.2.1-rc.1", tags), "v0.2.1-beta.10")

    def test_groups(self):
        with patch.object(notes, "git", side_effect=[[], ["fix(x): one", "feat!: two", "ci: three"]]):
            self.assertEqual(notes.render("v1.0.0", "a/b", "Notice"),
                             "Notice\n\n## New\n\n- feat!: two\n\n## Fixes\n\n- fix(x): one\n\n## Maintenance\n\n- ci: three")
        with patch.object(notes, "git", side_effect=[[], ["chore(release): bump", "fix: one"]]):
            self.assertEqual(notes.render("v1.0.0", "a/b"), "## Fixes\n\n- fix: one")

    def test_override(self):
        with patch.object(notes, "git", side_effect=AssertionError):
            self.assertEqual(notes.render("v1.0.0", "a/b", "Notice", "A\n\nB"), "A\n\nB")


if __name__ == "__main__":
    unittest.main()
