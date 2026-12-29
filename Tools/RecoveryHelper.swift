import AppKit
import Darwin

/// Runs only for the lifetime of one notch UI. No polling, login item,
/// network access, chat data, or permission to launch the desktop itself.
@main
enum RecoveryHelper {
    private static func lostParent() -> Bool {
        var byte: UInt8 = 0
        while true {
            let n = read(STDIN_FILENO, &byte, 1)
            if n == -1 && errno == EINTR { continue }
            return n == 0   // EOF without an intentional cancellation
        }
    }

    static func main() {
        let args = CommandLine.arguments
        guard args.count == 4, ["follow", "manual"].contains(args[1]), lostParent() else { return }
        let desktopID = args[2], session = args[3]
        let url = URL(fileURLWithPath: args[0]).resolvingSymlinksInPath().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard url.pathExtension == "app", let bundle = Bundle(url: url),
              let identifier = bundle.bundleIdentifier, identifier != desktopID,
              let defaults = UserDefaults(suiteName: identifier) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard let delay = RecoveryPolicy.delay(session, at: now, defaults: defaults) else {
            NSLog("Codex Notch recovery paused after dismissal or repeated exits")
            return
        }
        Thread.sleep(forTimeInterval: delay)

        // Re-check *after* backoff. A new Codex process, a manual relaunch,
        // or a quit during the delay supersedes this instance.
        let desktops = NSRunningApplication.runningApplications(withBundleIdentifier: desktopID)
        guard desktops.contains(where: {
            !$0.isTerminated &&
            RecoveryPolicy.identity(pid: $0.processIdentifier, launched: $0.launchDate) == session
        }), !NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .contains(where: { !$0.isTerminated }),
           RecoveryPolicy.reserve(session, at: ProcessInfo.processInfo.systemUptime, defaults: defaults)
        else { return }

        if args[1] == "follow" {
            // No -k and no fallback to "open". Never kill another copy, or
            // undo an explicit launchctl bootout during removal or upgrade.
            let job = Process()
            job.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            job.arguments = ["kickstart", "gui/\(getuid())/\(identifier).follow"]
            do {
                try job.run()
                job.waitUntilExit()
                if job.terminationStatus != 0 { NSLog("Codex Notch follow job unavailable") }
            } catch { NSLog("Unable to request Codex Notch recovery: %@", error.localizedDescription) }
        } else {
            // Standalone installs have no launchd job. Re-open this very
            // bundle in the background, keeping the automatic dismissal gate.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            config.arguments = ["--recover-codex"]
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if let error { NSLog("Codex Notch recovery failed: %@", error as NSError) }
                exit(error == nil ? 0 : 1)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(10))
        }
    }
}
