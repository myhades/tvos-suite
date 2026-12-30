"""Keep disposable preview work separate from snapshots, media and account state."""
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / ".preview"
SCRATCH = CACHE / "tmp"
REOPEN_PROFILE = 42  # Ask the reset preview supervisor to reuse the current profile.


def temporary_workspace(prefix):
    SCRATCH.mkdir(mode=0o700, parents=True, exist_ok=True)
    return TemporaryDirectory(prefix=prefix + "-", dir=SCRATCH)


@contextmanager
def staged_output(destination):
    """Publish a complete file within .preview and discard any failed write."""
    with temporary_workspace("write") as directory:
        staged = Path(directory) / destination.name
        yield staged
        staged.replace(destination)
