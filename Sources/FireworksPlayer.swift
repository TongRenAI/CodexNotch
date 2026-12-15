import AppKit
import QuartzCore
import Metal

/// Older chats may still have their original Stop hook in memory. Honor its
/// existing advisory lock and cooldown without writing to the old plug-in.
final class LegacyPlayback {
    private let folder: URL
    private var handle: Int32 = -1
    private var releaseAt: TimeInterval = 0
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/plugins/data/answer-fireworks-local-answer-fireworks")) {
        self.folder = folder
    }
    deinit { release() }
    func release() {
        if handle >= 0 { close(handle) }
        handle = -1
        releaseAt = 0
    }
    func acquire(manual: Bool, now: Date = Date()) -> Bool {
        let uptime = ProcessInfo.processInfo.systemUptime
        if handle >= 0 && uptime >= releaseAt { release() }
        if handle >= 0 && !manual { return false }
        if handle < 0 {
            let lock = folder.appendingPathComponent("animation.lock")
            let fd = open(lock.path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
            if fd < 0 { return errno == ENOENT }
            var info = stat()
            guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
                  flock(fd,LOCK_EX|LOCK_NB) == 0 else { close(fd); return false }
            handle = fd
            if !manual {
                let json = folder.appendingPathComponent("playback-window.json")
                var meta = stat()
                if lstat(json.path,&meta) == 0, meta.st_mode & S_IFMT == S_IFREG, meta.st_size < 4096,
                   let data = try? Data(contentsOf:json), let dict = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                   let previous = dict["startedAtEpoch"] as? Double,
                   (0..<CompletionMonitor.coalescing).contains(now.timeIntervalSince1970-previous) {
                    release()
                    return false
                }
            }
        }
        releaseAt = uptime+CompletionMonitor.coalescing
        DispatchQueue.main.asyncAfter(deadline:.now()+CompletionMonitor.coalescing+0.01) { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime >= self.releaseAt else { return }
            self.release()
        }
        return true
    }
}

final class FireworkPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let surface = CAMetalLayer()

    init(screen: NSScreen, device: MTLDevice) {
        let frame = screen.frame
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenAuxiliary]
        level = .floating
        setFrame(frame,display:false)
        let view = NSView(frame:NSRect(origin:.zero,size:frame.size))
        surface.device = device
        surface.pixelFormat = .bgra8Unorm
        surface.isOpaque = false
        surface.backgroundColor = CGColor.clear
        surface.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        surface.framebufferOnly = true
        surface.displaySyncEnabled = true
        surface.allowsNextDrawableTimeout = true
        surface.contentsScale = screen.backingScaleFactor
        surface.frame = view.bounds
        surface.drawableSize = CGSize(width:frame.width*screen.backingScaleFactor,height:frame.height*screen.backingScaleFactor)
        view.layer = surface
        view.wantsLayer = true
        contentView = view
    }
}

/// Panels have no controls, never activate the app and are destroyed after eight seconds.
final class FireworksPlayer {
    private let lease: LegacyPlayback
    private let assets: URL?
    private let drawing = DispatchQueue(label:"local.codexnotch.fireworks",qos:.userInitiated)
    private let available = DispatchSemaphore(value:1)
    private var renderer: FireworkRenderer?
    var library = EffectLibrary()
    private var deck = EffectDeck()
    private(set) var currentEffect:CompletionEffect = .fireworks
    private var timer: Timer?
    private var startTime: TimeInterval = 0
    private var generation = 0
    private var preparing = false
    private(set) var panels = [FireworkPanel]()
    private(set) var framesPresented = 0
    var playing: Bool { preparing || timer != nil }
    var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    init(assets: URL? = Bundle.main.resourceURL?.appendingPathComponent("Fireworks"),
         lease: LegacyPlayback = LegacyPlayback()) {
        self.assets = assets
        self.lease = lease
    }

    @discardableResult
    func play(effect:CompletionEffect = .fireworks, manual: Bool = false, beforeDisplay: (([FireworkPanel])->Void)? = nil,
              failure: (() -> Void)? = nil) -> Bool {
        guard !playing, !reduced, let assets, !NSScreen.screens.isEmpty, lease.acquire(manual:manual) else { return false }
        preparing = true
        generation += 1
        let ticket = generation
        if let renderer {
            begin(renderer,selection:effect,beforeDisplay:beforeDisplay)
        } else {
            drawing.async { [weak self] in
                let engine = try? FireworkRenderer(resources:assets)
                DispatchQueue.main.async {
                    guard let self, ticket == self.generation else { return }
                    guard let engine else {
                        self.preparing = false
                        self.lease.release()
                        failure?()
                        return
                    }
                    self.renderer = engine
                    self.begin(engine,selection:effect,beforeDisplay:beforeDisplay)
                }
            }
        }
        return true
    }

    private func begin(_ engine: FireworkRenderer, selection:CompletionEffect, beforeDisplay: (([FireworkPanel])->Void)?) {
        preparing = false
        guard !reduced else { return }
        panels = NSScreen.screens.filter { !$0.frame.isEmpty }.map { FireworkPanel(screen:$0,device:engine.device) }
        guard !panels.isEmpty else { return }
        currentEffect = deck.take(selection,from:library)
        framesPresented = 0
        beforeDisplay?(panels)
        panels.forEach { $0.orderFrontRegardless() }
        startTime = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval:1/60.0,repeats:true) { [weak self] _ in self?.step() }
        t.tolerance = 0.001
        timer = t
        RunLoop.main.add(t,forMode:.common)
        step()
    }

    private func step() {
        let elapsed = ProcessInfo.processInfo.systemUptime-startTime
        guard elapsed >= 0, elapsed < FireworkScene.duration, let renderer else { stop(); return }
        // Drop a frame if a display is busy. Never wait for a drawable on the UI thread.
        guard available.wait(timeout:.now()) == .success else { return }
        let layers = panels.map(\.surface)
        let style = currentEffect
        let ticket = generation
        drawing.async { [weak self, available] in
            defer { available.signal() }
            autoreleasepool {
                var rendered = 0
                for layer in layers {
                    if let drawable = layer.nextDrawable(),
                       renderer.render(to:drawable.texture,at:elapsed,effect:style,present:drawable) != nil {
                        rendered += 1
                    }
                }
                if rendered == layers.count {
                    DispatchQueue.main.async {
                        guard let self, self.generation == ticket else { return }
                        self.framesPresented += 1
                    }
                }
            }
        }
    }

    func stop() {
        generation += 1
        preparing = false
        timer?.invalidate()
        timer = nil
        panels.forEach { $0.orderOut(nil); $0.close() }
        panels.removeAll()
    }
}
