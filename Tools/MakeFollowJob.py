"""Emit a per-user macOS job. No login launch, clock schedule or keep-alive directive."""
from pathlib import Path
import plistlib
import sys

def configuration(app, profile, label):
    return {
        "Label": label,
        "AssociatedBundleIdentifiers": ["io.github.codexnotch.app"],
        "ProgramArguments": [str(app / "Contents/MacOS/CodexNotch"), "--follow-codex"],
        "RunAtLoad": False,
        "LimitLoadToSessionType": "Aqua",
        "ThrottleInterval": 2,
        "WatchPaths": [str(profile / "Last Version"), str(profile / "SingletonLock")],
    }

if __name__ == "__main__":
    home = Path.home()
    settings = configuration(home / "Applications/CodexNotch.app",
                             home / "Library/Application Support/Codex",
                             "io.github.codexnotch.app.follow")
    if len(sys.argv) != 2:
        raise SystemExit("output .plist path required")
    Path(sys.argv[1]).write_bytes(plistlib.dumps(settings, sort_keys=False))
