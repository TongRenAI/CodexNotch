import AppKit

/// Disposable GUI integration fixture. It can only target the mock desktop
/// in the same temporary directory, never Codex or an installed notch.
@main
final class RecoveryProbe: NSObject, NSApplicationDelegate {
    private let root = Bundle.main.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent()
    private let pid = ProcessInfo.processInfo.processIdentifier
    private var lifetime: HostLifetime?

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = RecoveryProbe()
        withExtendedLifetime(delegate) { app.delegate = delegate; app.run() }
    }

    func report(_ event: String) {
        let file = root.appendingPathComponent("\(event).\(pid)")
        try! Data().write(to: file, options: .atomic)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ["/tmp", "/private/tmp"].contains(root.deletingLastPathComponent().path),
              root.lastPathComponent.hasPrefix("NotchRecoveryTest."),
              let id = Bundle.main.bundleIdentifier, id.hasPrefix("io.github.codexnotch.fixture."),
              let host = Bundle.main.object(forInfoDictionaryKey: "MockDesktop") as? String,
              host.hasPrefix("io.github.codexnotch.fixture."), host.hasSuffix(".desktop") else { exit(2) }
        let args = CommandLine.arguments
        if id == host {
            report("desktop")
        } else {
            let link = HostLifetime(bundleID: host)
            lifetime = link
            let follow = args.contains("--follow-codex")
            let restore = args.contains("--recover-codex")
            let ok = link.attach(automatic: follow || restore, followsJob: follow, wait: 0.6) {
                self.report("detached")
                NSApp.terminate(nil)
            }
            guard ok else { report("ignored"); NSApp.terminate(nil); return }
            report(link.hiddenForHost ? "hidden" : "visible")
            report(follow ? "follow" : restore ? "recovered" : "manual")
        }
        let input = root.appendingPathComponent("request.\(pid)")
        _ = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [self] _ in
            guard let action = try? String(contentsOf: input, encoding: .utf8) else { return }
            switch action {
            case "hide":
                try? FileManager.default.removeItem(at:input)
                lifetime?.hiddenForHost = true
                if lifetime?.hiddenForHost == true { report("concealed") }
            case "quit": lifetime?.dismiss(); NSApp.terminate(nil)
            case "zero": NSApp.terminate(nil)
            case "error": _exit(23)
            case "kill": kill(getpid(), SIGKILL)
            default: break
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { [self] in
            lifetime?.dismiss()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { lifetime?.stop() }
}
