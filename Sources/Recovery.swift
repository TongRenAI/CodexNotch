import Foundation
import Darwin

/// This policy is shared by the UI and its one-shot recovery helper. A new
/// desktop session and a deliberate manual launch both get a fresh budget.
enum RecoveryPolicy {
    static let dismissedKey = "dismissedDesktopInstanceV1"
    static let hiddenKey = "hiddenDesktopInstanceV1"
    static let historyKey = "notchRecoveryHistoryV1"
    static let delays: [TimeInterval] = [1, 3, 8]
    static let window: TimeInterval = 60

    static func identity(pid: pid_t, launched: Date?) -> String {
        let milliseconds = Int64((launched?.timeIntervalSince1970 ?? 0) * 1000)
        return "\(pid)-\(milliseconds)"
    }

    static func accepts(_ session: String, automatic: Bool, defaults: UserDefaults) -> Bool {
        if automatic && defaults.string(forKey: dismissedKey) == session { return false }
        if !automatic { defaults.removeObject(forKey: historyKey) }
        // A recovering UI must not expose the panel during a screen share.
        // An explicit Finder launch or a fresh desktop session shows it again.
        if !automatic || defaults.string(forKey: hiddenKey) != session {
            defaults.removeObject(forKey: hiddenKey)
        }
        defaults.removeObject(forKey: dismissedKey)
        return true
    }

    static func recent(_ session: String, at now: TimeInterval, defaults: UserDefaults) -> [TimeInterval] {
        guard let record = defaults.dictionary(forKey: historyKey),
              record["session"] as? String == session,
              let times = record["attempts"] as? [TimeInterval] else { return [] }
        return times.filter { $0 <= now && now - $0 < window }
    }

    static func delay(_ session: String, at now: TimeInterval, defaults: UserDefaults) -> TimeInterval? {
        guard defaults.string(forKey: dismissedKey) != session else { return nil }
        let count = recent(session, at: now, defaults: defaults).count
        return count < delays.count ? delays[count] : nil
    }

    static func reserve(_ session: String, at now: TimeInterval, defaults: UserDefaults) -> Bool {
        guard delay(session, at: now, defaults: defaults) != nil else { return false }
        defaults.set(["session": session, "attempts": recent(session, at: now, defaults: defaults) + [now]],
                     forKey: historyKey)
        return true
    }
}

/// The write end belongs exclusively to this UI process. An explicit stop
/// writes a byte. Loss of the process closes the pipe even for exit(0) or
/// SIGKILL. Never send a cancellation from deinit or applicationWillTerminate.
final class RecoveryGuard {
    private var cancellation: Pipe?

    func arm(for session: String, desktopID: String, followsJob: Bool) {
        cancel()
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        let fd = writer.fileDescriptor
        // A quota subprocess must never hold the pipe open. A helper that
        // already exited must never cause SIGPIPE when the user clicks Quit.
        guard fcntl(fd, F_SETFD, FD_CLOEXEC) != -1, fcntl(fd, F_SETNOSIGPIPE, 1) != -1 else {
            NSLog("Codex Notch could not configure the recovery pipe")
            return
        }
        let helper = Process()
        helper.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/NotchRecovery")
        helper.arguments = [followsJob ? "follow" : "manual", desktopID, session]
        helper.standardInput = pipe
        helper.standardOutput = FileHandle.nullDevice
        #if !NOTCH_FIXTURES
        helper.standardError = FileHandle.nullDevice
        #endif
        do {
            try helper.run()
            cancellation = pipe
        } catch {
            NSLog("Codex Notch could not start its recovery helper: %@", error.localizedDescription)
        }
    }

    func cancel() {
        guard let pipe = cancellation else { return }
        let writer = pipe.fileHandleForWriting
        cancellation = nil
        var stop: UInt8 = 1
        while write(writer.fileDescriptor, &stop, 1) < 0 && errno == EINTR {}
        try? writer.close()
    }
}
