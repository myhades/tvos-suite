"""Convert navigation recordings to the project's stereo WAV files."""
import argparse
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile

DEST = Path(__file__).resolve().parents[2] / "assets/sounds"
CUES = ("focus_change_app_icon", "focus_change_small", "focus_change_large",
        "navigation_push", "navigation_pop")


def import_sounds(archive):
    DEST.mkdir(parents=True, exist_ok=True)
    with ZipFile(archive) as source, tempfile.TemporaryDirectory(dir=DEST) as tmp:
        stage = Path(tmp)
        for cue in CUES:
            matches = [p for p in source.namelist() if Path(p).name == cue + ".caf"]
            if len(matches) != 1:
                raise ValueError(f"Expected one {cue}.caf in {archive}")
            caf = stage / (cue + ".caf")
            caf.write_bytes(source.read(matches[0]))
            subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", str(caf),
                            "-map", "0:a:0", "-map_metadata", "-1", "-ar", "48000",
                            "-ac", "2", "-c:a", "pcm_s16le", str(caf.with_suffix(".wav"))], check=True)
        for cue in CUES:
            (stage / (cue + ".wav")).replace(DEST / (cue + ".wav"))
    print(f"Imported {len(CUES)} navigation sounds to {DEST}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    import_sounds(parser.parse_args().archive)
