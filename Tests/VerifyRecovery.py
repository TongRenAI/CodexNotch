"""Opt-in macOS GUI test with two disposable, windowless apps and a temporary job."""
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time
import uuid

src = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(src / "Tools"))
from MakeFollowJob import configuration


def run(*args, **options):
    return subprocess.run(args, check=True, **options)


def exercise(root):
    key = "io.github.codexnotch.fixture." + uuid.uuid4().hex
    desktop, ui = key + ".desktop", key + ".ui"
    domain = "gui/" + str(os.getuid())
    service = domain + "/" + ui + ".follow"
    cache = os.environ.get("SWIFT_MODULECACHE_PATH", str(root / "cache"))
    compiler = ["/usr/bin/xcrun", "swiftc", "-D", "NOTCH_FIXTURES", "-swift-version", "5",
                "-target", os.uname().machine + "-apple-macosx13.0", "-module-cache-path", cache]
    run(*compiler, "Sources/Recovery.swift", "Sources/HostLifetime.swift",
        "Tests/RecoveryProbe.swift", "-o", root / "probe", cwd=src)
    run(*compiler, "Sources/Recovery.swift", "Tools/RecoveryHelper.swift",
        "-o", root / "NotchRecovery", cwd=src)

    def bundle(name, identifier, helper):
        folder = root / (name + ".app") / "Contents"
        (folder / "MacOS").mkdir(parents=True)
        info = dict(CFBundleIdentifier=identifier, CFBundlePackageType="APPL",
                    CFBundleName=name, CFBundleExecutable=name, CFBundleVersion="1",
                    CFBundleShortVersionString="1.0", LSMinimumSystemVersion="13.0",
                    LSMultipleInstancesProhibited=True, LSUIElement=True, MockDesktop=desktop)
        (folder / "Info.plist").write_bytes(plistlib.dumps(info))
        run("/bin/cp", root / "probe", folder / "MacOS" / name)
        if helper:
            (folder / "Helpers").mkdir()
            exe = folder / "Helpers" / "NotchRecovery"
            run("/bin/cp", root / "NotchRecovery", exe)
            run("/usr/bin/codesign", "-fs", "-", exe)
        run("/usr/bin/codesign", "-fs", "-", folder.parent)
        return folder.parent

    host = bundle("MockDesktop", desktop, False)
    notch = bundle("CodexNotch", ui, True)
    job = configuration(notch, root, ui + ".follow")
    job["AssociatedBundleIdentifiers"] = [ui]
    job["StandardErrorPath"] = str(root / "stderr")
    plist = root / "job.plist"
    plist.write_bytes(plistlib.dumps(job))
    started = time.monotonic()
    children = []

    def log(*args):
        print("%.2fs" % (time.monotonic() - started), *args, flush=True)

    def launch(app):
        p = subprocess.Popen([app / "Contents" / "MacOS" / app.stem])
        children.append(p)
        return p.pid

    def events(name):
        return {int(p.suffix[1:]) for p in root.glob(name + ".*")}

    def live():
        for proc in children:
            proc.poll()
        ps = run("/bin/ps", "-axo", "pid=,ppid=,pgid=,comm=", capture_output=True, text=True)
        return {int(line.split()[0]): line.strip() for line in ps.stdout.splitlines()
                if ("/tmp/" + root.name + "/") in line and "/Contents/" in line}

    def wait_for(check, title, timeout=6):
        until = time.monotonic() + timeout
        while time.monotonic() < until:
            result = check()
            if result:
                log("PASS", title)
                return result
            time.sleep(0.12)
        if (root / "stderr").exists():
            print((root / "stderr").read_text()[-1600:], flush=True)
        raise AssertionError((title, live(), sorted(p.name for p in root.iterdir())))

    def request(pid, action):
        assert pid in live(), (pid, live())
        (root / ("request.%s" % pid)).write_text(action)
        wait_for(lambda: pid not in live(), action + " exited")

    def current(mode, before=None, timeout=6):
        pid = wait_for(lambda: (events(mode) - (before or set())) & live().keys(),
                       mode + " attached", timeout).pop()
        def paired():
            procs = live()
            observers = [line for line in procs.values() if line.endswith("/Helpers/NotchRecovery")]
            return len(observers) == 1 and int(observers[0].split()[1]) == pid
        wait_for(paired, "one waiting helper for the UI")
        return pid

    def no_notch():
        return all("/MockDesktop.app/" in line for line in live().values())

    def remains_closed(duration=1.7):
        wait_for(no_notch, "no UI or leftover recovery helper", 4)
        time.sleep(duration)
        assert no_notch(), live()
        log("PASS stayed closed")

    def kick():
        run("/bin/launchctl", "kickstart", service)

    loaded = False
    try:
        run("/bin/launchctl", "bootstrap", domain, plist)
        loaded = True
        time.sleep(0.4)
        assert no_notch() and not events("ignored")
        log("PASS loading the job does not start the UI")
        kick()
        wait_for(lambda: events("ignored"), "absent host rejected")
        run("/usr/bin/open", "-g", "-j", host)
        host_pid = wait_for(lambda: events("desktop") & live().keys(), "mock desktop ready").pop()
        (root / "Last Version").write_text("mock")
        pid = current("follow")
        assert pid in events("visible")
        (root / ("request.%s" % pid)).write_text("hide")
        wait_for(lambda: pid in events("concealed"), "hide for this desktop instance")
        for action, delay in [("zero", 1), ("kill", 3), ("error", 8)]:
            before = events("follow")
            start = time.monotonic()
            request(pid, action)
            pid = current("follow", before, delay + 6)
            assert pid in events("hidden"), "recovery exposed a hidden UI"
            assert time.monotonic() - start >= delay - 0.1
            assert len(events("follow") - before) == 1
        request(pid, "zero")
        remains_closed()
        log("PASS fourth unexpected exit suspended")
        pid = launch(notch)
        assert current("manual") == pid
        assert pid in events("visible"), "explicit launch did not reveal the hidden UI"
        log("PASS hidden through recovery, visible after explicit launch")
        request(pid, "zero")
        pid = current("recovered")
        request(pid, "quit")
        remains_closed()
        previous = events("ignored")
        kick()
        wait_for(lambda: events("ignored") - previous, "manual dismissal survives launch trigger")
        remains_closed(0.3)
        request(host_pid, "quit")
        host_pid = launch(host)
        wait_for(lambda: host_pid in events("desktop"), "new desktop instance ready")
        kick()
        pid = current("follow")
        request(pid, "quit")
        remains_closed()
        previous = events("ignored")
        kick()
        wait_for(lambda: events("ignored") - previous, "follow job obeys explicit quit")
        remains_closed(0.3)
        pid = launch(notch)
        assert current("manual") == pid
        request(host_pid, "quit")
        wait_for(lambda: pid in events("detached"), "host shutdown detached the follower")
        remains_closed()
        host_pid = launch(host)
        wait_for(lambda: host_pid in events("desktop"), "last desktop ready")
        kick()
        pid = current("follow")
        request(pid, "kill")
        request(host_pid, "quit")
        remains_closed()
        log("PASS closing the desktop during backoff cancels recovery")
        host_pid = launch(host)
        wait_for(lambda: host_pid in events("desktop"), "desktop ready for removal test")
        kick()
        pid = current("follow")
        run("/bin/launchctl", "bootout", service)
        loaded = False
        remains_closed()
        log("PASS removing the job does not re-open the app")
        request(host_pid, "quit")
    finally:
        if loaded:
            subprocess.run(["/bin/launchctl", "bootout", service], check=False)
        for pid, line in live().items():
            if "/MacOS/" in line:
                (root / ("request.%s" % pid)).write_text("quit")
        for child in children:
            child.wait(timeout=5)
        wait_for(lambda: not live(), "temporary processes removed", 13)
        for identifier in (ui, desktop):
            subprocess.run(["/usr/bin/defaults", "delete", identifier],
                           stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="NotchRecoveryTest.") as work:
        exercise(Path(work))
