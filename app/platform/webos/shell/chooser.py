"""Read-only Home Chooser detection. A selected launcher is still managed externally."""
from pathlib import Path

ID = "org.webosbrew.homechooser"
APPLICATIONS = Path("/media/developer/apps/usr/palm/applications")
CHOICE = Path("/var/lib/webosbrew/homechooser/home")
PROFILE = Path("/var/webos-profile/override") / (ID + ".json")


def installed():
    # The directory exists before its appinfo is written during a live install.
    return (APPLICATIONS / ID).is_dir() or PROFILE.exists()


def selected_home():
    # The stored choice can differ from the effective Home during recovery.
    try:
        return CHOICE.read_text(encoding="utf-8").strip()
    except FileNotFoundError:
        return ""
    except (OSError, UnicodeError):
        return None
