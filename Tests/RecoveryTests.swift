import Foundation

@main
struct RecoveryTests {
    static func main() {
        typealias P = RecoveryPolicy
        let suite = "io.github.codexnotch.fixture." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let a = P.identity(pid: 11, launched: Date(timeIntervalSince1970: 1000))
        let b = P.identity(pid: 11, launched: Date(timeIntervalSince1970: 1001))
        let c = P.identity(pid: 12, launched: nil)
        var count = 0
        func expect(_ test: Bool, _ message: String) {
            precondition(test, message)
            count += 1
        }
        func delay(_ t: Double) -> Double? { P.delay(a, at: t, defaults: prefs) }
        func take(_ t: Double) -> Bool { P.reserve(a, at: t, defaults: prefs) }
        expect(a == "11-1000000" && c == "12-0", "compatible dismissal tokens")
        expect(a != b, "different desktop launches with a recycled PID")
        expect(P.accepts(a, automatic: true, defaults: prefs), "initial attach")
        expect(delay(100) == 1 && take(101), "first recovery")
        expect(P.accepts(a, automatic: true, defaults: prefs), "automatic attach")
        expect(delay(102) == 3 && take(105), "automatic relaunch keeps budget")
        expect(delay(106) == 8 && take(114), "third recovery")
        expect(delay(115) == nil && !take(115), "reject fourth recovery")
        expect(delay(160.9) == nil && delay(161) == 8, "sliding window")
        expect(delay(174) == 1, "steady run resets the delay")
        expect(delay(90) == 1, "uptime cannot carry over from previous boot")
        expect(P.delay(b, at: 115, defaults: prefs) == 1, "new host gets full budget")
        prefs.set(a, forKey: P.dismissedKey)
        expect(!P.accepts(a, automatic: true, defaults: prefs), "dismissed UI stays closed")
        expect(delay(400) == nil && !take(400), "dismissal during backoff wins")
        expect(P.accepts(a, automatic: false, defaults: prefs), "manual open permitted")
        expect(delay(115) == 1, "manual open clears old budget")
        prefs.set(a, forKey: P.dismissedKey)
        expect(P.accepts(b, automatic: true, defaults: prefs), "new desktop launches normally")
        expect(prefs.string(forKey: P.dismissedKey) == nil, "stale dismissal removed")
        prefs.set(a, forKey: P.hiddenKey)
        expect(P.accepts(a, automatic: true, defaults: prefs) && delay(170) == 1, "hidden UI is still recoverable")
        expect(prefs.string(forKey: P.hiddenKey) == a, "recovery keeps the notch hidden for that host")
        expect(P.accepts(a, automatic: false, defaults: prefs) && prefs.string(forKey:P.hiddenKey) == nil,
               "opening in Finder reveals the notch")
        prefs.set(a, forKey:P.hiddenKey)
        expect(P.accepts(b, automatic: true, defaults: prefs) && prefs.string(forKey:P.hiddenKey) == nil,
               "a new host does not inherit a previous hide")
        print("Recovery checks passed: \(count)")
    }
}
