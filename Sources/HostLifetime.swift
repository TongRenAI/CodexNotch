import AppKit

/// The macOS job is demand-only. A changed startup file is a hint, never proof
/// that the desktop application exists. No quota access occurs until this gate opens.
final class HostLifetime {
    static let desktopID = "com.openai.codex"
    private let bundleID: String
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?
    private var host: NSRunningApplication?
    private var onFinish: (() -> Void)?
    private var endCheck: Timer?
    private let recovery = RecoveryGuard()
    private var followsJob = false
    private var misses = 0
    var onReplacement: (() -> Void)?

    var hiddenForHost: Bool {
        get {
            guard let host else { return false }
            return defaults.string(forKey: RecoveryPolicy.hiddenKey) == identity(host)
        }
        set {
            guard let host else { return }
            if newValue { defaults.set(identity(host), forKey: RecoveryPolicy.hiddenKey) }
            else { defaults.removeObject(forKey: RecoveryPolicy.hiddenKey) }
        }
    }

    init(bundleID: String = HostLifetime.desktopID, defaults: UserDefaults = .standard) {
        self.bundleID = bundleID
        self.defaults = defaults
    }

    private func identity(_ app: NSRunningApplication) -> String {
        RecoveryPolicy.identity(pid:app.processIdentifier,launched:app.launchDate)
    }
    private func findHost() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier:bundleID)
            .first { !$0.isTerminated && $0.processIdentifier > 0 }
    }

    /// A normal manual launch overrides an explicit dismissal for this session.
    /// Automatic launches get a small grace period for Launch Services registration.
    func attach(automatic: Bool, followsJob: Bool = false,
                wait: TimeInterval = 2, onExit: @escaping () -> Void) -> Bool {
        var live = findHost()
        let deadline = ProcessInfo.processInfo.systemUptime + (automatic ? wait : 0)
        while live == nil && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            live = findHost()
        }
        guard let app = live,
              RecoveryPolicy.accepts(identity(app), automatic:automatic, defaults:defaults) else { return false }
        self.followsJob = followsJob
        track(app)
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
    private func track(_ app: NSRunningApplication) {
        let replacing = host != nil
        host = app
        misses = 0
        recovery.arm(for:identity(app), desktopID:bundleID, followsJob:followsJob)
        if replacing {
            hiddenForHost = false
            onReplacement?()
        }
    }
    private func refresh() {
        guard let current = host else { return }
        if !current.isTerminated, NSRunningApplication(processIdentifier:current.processIdentifier)?.bundleIdentifier == bundleID {
            misses = 0
            return
        }
        if let replacement = findHost() {
            if identity(replacement) != identity(current) { track(replacement) }
            else { host = replacement; misses = 0 }
            return
        }
        // Launch Services can briefly lose an otherwise live desktop on wake.
        // A single failed lookup must not be treated as an intentional quit.
        misses += 1
        if !current.isTerminated && misses < 3 { return }
        let done = onFinish
        // A confirmed host exit disarms recovery. If the lookup alone
        // failed, let the helper independently check this desktop instance.
        if current.isTerminated { recovery.cancel() }
        stop()
        done?()
    }
    func dismiss() {
        recovery.cancel()
        hiddenForHost = false
        if let host { defaults.set(identity(host),forKey:RecoveryPolicy.dismissedKey) }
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
