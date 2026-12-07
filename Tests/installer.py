"""Exercise the real installer control flow with fake open/alert commands."""
import os
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / "Scripts/InstallUpdate.sh").read_text()
for mode in ("success", "rename_failure", "relaunch_failure", "still_running"):
    with tempfile.TemporaryDirectory(prefix="Inbox Counts test ") as root:
        root = Path(root)
        destination = root / "Inbox Counts.app"
        destination.mkdir()
        (destination / "version").write_text("old")
        staging = root / "staging"
        replacement = staging / "Inbox Counts.app"
        replacement.mkdir(parents=True)
        (replacement / "version").write_text("new")
        opened = root / "opened"
        opener = root / "open"
        opener.write_text('#!/bin/bash\n' + (
            'if [ "$(cat "$1/version")" = new ]; then exit 1; fi\n'
            if mode == "relaunch_failure" else ''
        ) + 'echo opened >> "$OPEN_LOG"\n')
        opener.chmod(0o755)
        bindir = root / "bin"
        bindir.mkdir()
        mover = bindir / "mv"
        mover.write_text('#!/bin/bash\n' + (
            'if [[ "$2" == "$REPLACEMENT" ]]; then exit 1; fi\n'
            if mode == "rename_failure" else ''
        ) + 'exec /bin/mv "$@"\n')
        mover.chmod(0o755)
        script = root / "install.sh"
        script.write_text(source.replace('/usr/bin/open', '"' + str(opener) + '"')
                         .replace('/usr/bin/osascript', '/usr/bin/true')
                         .replace('attempt<60', 'attempt<1').replace('/bin/sleep 1', '/usr/bin/true'))
        result = subprocess.run(["/bin/bash", str(script), str(os.getpid()) if mode == "still_running" else "2147483647", str(destination), str(staging)],
                                env={**os.environ, "PATH": str(bindir) + ":/usr/bin:/bin",
                                     "OPEN_LOG": str(opened), "REPLACEMENT": str(replacement)}, check=False)
        assert result.returncode == (0 if mode == "success" else 1), mode
        assert (destination / "version").read_text() == ("new" if mode == "success" else "old"), mode
        assert not staging.exists(), mode
        if mode == "still_running":
            assert not opened.exists(), mode
        else:
            assert opened.read_text().strip() == "opened", mode
        print(f"Passed installer {mode} test.")
