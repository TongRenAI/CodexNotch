import AppKit

/// Uses invisible panels, a private lock and no Codex database or global preferences.
@main struct PlaybackProbe {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let url = folder.appendingPathComponent("animation.lock")
        try Data().write(to:url)
        let assets = URL(fileURLWithPath:CommandLine.arguments[1])
        let lease = LegacyPlayback(folder:folder)
        let player = FireworksPlayer(assets:assets,lease:lease)
        let screens = NSScreen.screens
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var started: TimeInterval?
        var valid = false
        var picked:CompletionEffect?
        var windows = [WeakPanel]()
        var overlayTookFocus = false
        func spin(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                RunLoop.current.run(until:Date().addingTimeInterval(0.01))
                if app.isActive || player.panels.contains(where:{ $0.isKeyWindow || $0.isMainWindow }) {
                    overlayTookFocus = true
                }
            }
        }
        print("displays=\(screens.count), reduceMotion=\(player.reduced)")
        if player.reduced {
            guard !player.play() else { exit(3) }
            print("Reduced motion respected")
            return
        }
        let style = CompletionEffect.restored(CommandLine.arguments.dropFirst(2).first)
        print("style=\(style.name)")
        let triggered = player.play(effect:style,beforeDisplay:{ panels in
            panels.forEach { $0.alphaValue = 0 }
            picked = player.currentEffect
            started = ProcessInfo.processInfo.systemUptime
            windows = panels.map(WeakPanel.init)
            valid = panels.count == screens.count && zip(panels,screens).allSatisfy { p,s in
                print("target=\(p.surface.drawableSize) scale=\(s.backingScaleFactor) frameMatch=\(p.frame == s.frame)")
                return p.ignoresMouseEvents && !p.canBecomeKey && !p.canBecomeMain && !p.isOpaque && !p.hasShadow &&
                    p.collectionBehavior.contains(.fullScreenAuxiliary) && p.frame == s.frame &&
                    p.contentView?.layer === p.surface && !p.surface.isOpaque && p.alphaValue == 0
            }
        })
        let deadline = Date().addingTimeInterval(13)
        while player.playing && Date() < deadline { spin(0.025) }
        guard let started else { print("Could not start overlay"); exit(4) }
        let duration = ProcessInfo.processInfo.systemUptime-started
        let frames = player.framesPresented
        guard let picked, picked != .random, picked == player.currentEffect,
              style == .random || picked == style else {print("Unstable or invalid scene");exit(6)}
        print("one concrete scene for all screens and frames: \(picked.name)")
        let clean = player.panels.isEmpty && !player.playing && windows.allSatisfy { $0.panel?.isVisible != true }
        let frontUnchanged = NSWorkspace.shared.frontmostApplication?.processIdentifier == front
        print("noPanelActivation=\(!overlayTookFocus)")
        let coalesced = !player.play()
        let another = LegacyPlayback(folder:folder)
        let held = !another.acquire(manual:true)
        lease.release()
        let released = another.acquire(manual:true)
        another.release()
        print(String(format:"elapsed=%.3f s frames=%d allDisplays=%.1f fps",duration,frames,Double(frames)/duration))
        print("trigger=\(triggered) valid=\(valid) cleaned=\(clean) focusUnchanged=\(frontUnchanged) coalesced=\(coalesced) lock=\(held && released)")
        guard triggered && valid && clean && !overlayTookFocus && duration > 7.95 && duration < 8.6 && frames > 280 &&
                coalesced && held && released else { exit(5) }
    }
    final class WeakPanel {
        weak var panel: NSPanel?
        init(_ panel: NSPanel) { self.panel = panel }
    }
}
