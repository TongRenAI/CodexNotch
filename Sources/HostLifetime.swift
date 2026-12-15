import AppKit

/// The macOS job is demand-only. A changed startup file is a hint, never proof
/// that the desktop application exists. No quota access occurs until this gate opens.
final class HostLifetime {
    static let desktopID = "com.openai.codex"
    private static let dismissedKey = "dismissedDesktopInstanceV1"
    private let bundleID: String
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?
    private var host: NSRunningApplication?
    private var onFinish: (() -> Void)?
    private var endCheck: Timer?

    init(bundleID: String = HostLifetime.desktopID, defaults: UserDefaults = .standard) {
        self.bundleID = bundleID
        self.defaults = defaults
    }

    static func identity(pid: pid_t, launched: Date?) -> String {
        let milliseconds = Int64((launched?.timeIntervalSince1970 ?? 0) * 1000)
        return "\(pid)-\(milliseconds)"
    }
    private func identity(_ app: NSRunningApplication) -> String {
        Self.identity(pid:app.processIdentifier,launched:app.launchDate)
    }
    private func findHost() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier:bundleID)
            .first { !$0.isTerminated && $0.processIdentifier > 0 }
    }

    /// A normal manual launch overrides an explicit dismissal for this session.
    /// Automatic launches get a small grace period for Launch Services registration.
    func attach(automatic: Bool, wait: TimeInterval = 2, onExit: @escaping () -> Void) -> Bool {
        var live = findHost()
        let deadline = ProcessInfo.processInfo.systemUptime + (automatic ? wait : 0)
        while live == nil && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            live = findHost()
        }
        guard let app = live else { return false }
        if let previous = defaults.string(forKey:Self.dismissedKey) {
            if automatic && previous == identity(app) { return false }
            defaults.removeObject(forKey:Self.dismissedKey)
        }
        host = app
        onFinish = onExit
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didTerminateApplicationNotification,object:nil,queue:.main
        ) { [weak self] event in
            guard let self, let object = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  object.processIdentifier == self.host?.processIdentifier else { return }
            self.refresh()
        }
        // Covers unannounced terminations. This timer only exists while the notch UI is running.
        let timer = Timer(timeInterval:2,repeats:true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer,forMode:.common)
        endCheck = timer
        return true
    }
    private func refresh() {
        guard let current = host else { return }
        if !current.isTerminated, NSRunningApplication(processIdentifier:current.processIdentifier)?.bundleIdentifier == bundleID {
            return
        }
        if let replacement = findHost() {
            host = replacement
            return
        }
        let done = onFinish
        stop()
        done?()
    }
    func dismiss() {
        if let host, !host.isTerminated { defaults.set(identity(host),forKey:Self.dismissedKey) }
    }
    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        endCheck?.invalidate()
        endCheck = nil
        host = nil
        onFinish = nil
    }
    deinit { stop() }
}
