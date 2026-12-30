import AppKit
import Metal
import QuartzCore

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    var fold: (() -> Void)?
    var quitTool: (() -> Void)?
    override func sendEvent(_ event:NSEvent) {
        // A non-activating panel can receive mouse movement without making
        // its scroll view the first responder. Route only this panel's events.
        if acceptsMouseMovedEvents && event.type == .mouseMoved {
            if let list = (contentView as? IslandView)?.recent, !list.isHidden { list.pointerMoved(to:event.locationInWindow) }
        }
        super.sendEvent(event)
    }
    override func cancelOperation(_ sender: Any?) { fold?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { fold?(); return }
        if let v=contentView as? IslandView,!v.reminders.isHidden,
           v.reminders.shelf.handleKey(event) {return}
        if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
            quitTool?()
            return
        }
        super.keyDown(with:event)
    }
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let activityQueue = DispatchQueue(label:"local.codexnotch.sessions",qos:.utility)
    private let quotaQueue = DispatchQueue(label:"local.codexnotch.quota",qos:.utility)
    private let store = SessionStore()
    private let sshActivity = SSHActivity()
    private let client = QuotaClient()
    private let completion = CompletionMonitor()
    private let fireworks = FireworksPlayer()
    private var checkingReplies = false
    private var lastReplyCheck = Date.distantPast
    private var monitorGeneration = 0
    private var menuOpen = false
    private var automaticFireworks: Bool {
        get { !UserDefaults.standard.bool(forKey:"disableReplyFireworks") }
        set { UserDefaults.standard.set(!newValue,forKey:"disableReplyFireworks") }
    }
    private var state = Readout()
    private var placement: Placement?
    private var page = NotchPage.folded
    private var didExpand:Bool { page.open }
    private var showingList:Bool { page == .sessions && !verify }
    private var lastPage = NotchPage.sessions
    private var snapshot:QuotaSnapshot?
    private var nextHandoff = Date.distantPast
    private var checkingHandoff = false
    private var dailyCheck = CardPlan.nextCheck(after:Date())
    private var notifications:NotchNotifications?
    private let publicFeed = ResetFeed()
    private var effect = CompletionEffect.restored(UserDefaults.standard.string(forKey:"v17.effect"))
    private var library = EffectLibrary(hidden:UserDefaults.standard.stringArray(forKey:"v19.hidden") ?? [])
    private var signals = IndicatorSignals()
    private lazy var questions = QuestionReminders(defaults:verify ? nil:.standard)
    private var breathOrigin:CFTimeInterval?
    private var animateIndicators = !UserDefaults.standard.bool(forKey:"v18.disableIndicatorMotion")
    private var canAnimate:Bool { animateIndicators && !fireworks.reduced && !idle && !avoiding }
    private var hintCounter = 0
    private var briefHideTimer: Timer?
    private var restoreItem: NSStatusItem?
    private var avoiding: Bool { briefHideTimer != nil || restoreItem != nil }
    private var idle = false
    private var reading = false
    private var lastGood = Date.distantPast
    private var lastRequest = Date.distantPast
    private var nextRequest = Date.distantPast
    private var lastSessionCheck = Date.distantPast
    private var timer: Timer?
    private var hideToken: Any?
    private var view: IslandView!
    private var panel: IslandPanel!
    private let verify = CommandLine.arguments.contains("--verify")
    private let followsJob = CommandLine.arguments.contains("--follow-codex")
    private var automatic: Bool { followsJob || CommandLine.arguments.contains("--recover-codex") }
    private let lifetime = HostLifetime()
    private(set) var verified = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundle = Bundle.main.bundleIdentifier
        if let id = bundle, let other = NSRunningApplication.runningApplications(withBundleIdentifier:id)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            if !verify && !automatic { other.activate(options:[]) }
            NSApp.terminate(nil)
            return
        }
        if !verify {
            let attached = lifetime.attach(automatic:automatic, followsJob:followsJob) { NSApp.terminate(nil) }
            guard attached else {
                NSApp.terminate(nil)
                return
            }
        }
        panel = IslandPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.title = tr("Codex 刘海","Codex Notch")
        view = IslandView(frame:.zero)
        panel.contentView = view
        panel.delegate = self
        panel.fold = { [weak self] in self?.expand(false) }
        for (wing,destination) in [(view.left,NotchPage.reminders), (view.right,NotchPage.sessions)] {
            wing.invoke = { [weak self] in
                guard let self else { return }
                self.show(self.page.toggling(destination))
            }
            wing.secondary = { [weak self] in self?.avoid() }
        }
        panel.quitTool = { [weak self] in
            self?.lifetime.dismiss()
            NSApp.terminate(nil)
        }
        view.quit.invoke = panel.quitTool
        view.visibilityButton.invoke = { [weak self] in
            guard let self else { return }
            self.present(self.makeVisibilityMenu(),from:self.view.visibilityButton)
        }
        lifetime.onReplacement = { [weak self] in self?.restoreNotch() }
        view.fold.invoke = { [weak self] in self?.expand(false) }
        configureReminders()
        view.refresh.invoke = { [weak self] in
            self?.readQuota(manual:true)
            if self?.page == .reminders { self?.refreshNews(force:true) }
        }
        view.clear.invoke = { [weak self] in self?.avoid() }
        view.openThread = { [weak self] session in self?.jump(to: session) }
        view.recent.ignoreQuestion = { [weak self] choice in self?.changeQuestion(choice) }
        view.recent.questionMenu = { [weak self] row, choices in
            guard let self,!choices.isEmpty,self.page == .sessions else {return}
            self.present(self.makeQuestionMenu(choices),from:row)
        }
        view.recent.retry.invoke = { [weak self] in
            self?.lastSessionCheck = .distantPast
            self?.tick()
        }
        NotificationCenter.default.addObserver(self,selector:#selector(reposition),
                    name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(motionPreferenceChanged),
                              name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        for event in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self,selector:#selector(pause),name:event,object:nil)
        }
        for event in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
                      NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self,selector:#selector(resume),name:event,object:nil)
        }
        if lifetime.hiddenForHost { hideNotch() }
        reposition()
        tick()
        let t = Timer(timeInterval:1,repeats:true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.18
        RunLoop.main.add(t,forMode:.common)
        timer = t
        if verify {
            DispatchQueue.main.asyncAfter(deadline:.now()+2.5) { [weak self] in self?.verifyFrames() }
            DispatchQueue.main.asyncAfter(deadline:.now()+21) { [weak self] in self?.finishCheck() }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard panel != nil else { return false }
        if avoiding { restoreNotch(); return false }
        reposition()
        show(lastPage)
        return false
    }
    @objc private func reposition() {
        placement = Placement.current()
        if placement == nil || avoiding || idle { suspendIndicators(); panel.orderOut(nil); return }
        paint()
        panel.orderFrontRegardless()
    }
    @objc private func pause() {
        idle = true
        suspendIndicators()
        publicFeed.stop()
        resetReplies()
        expand(false)
        panel.orderOut(nil)
    }
    @objc private func resume() {
        idle = false
        state.now = Date()
        nextHandoff = .distantPast
        nextRequest = .distantPast
        checkPermission()
        lastSessionCheck = .distantPast
        reposition()
        tick()
    }
    private func expand(_ value: Bool) {
        show(value ? lastPage : .folded)
    }
    private func show(_ target:NotchPage) {
        let value = target.open
        guard page != target, !value || (!idle && !avoiding) else { return }
        page = target
        if page != .reminders { _ = view.preferences.receipts.observe(nil,displayed:false,now:Date()) }
        if page == .sessions {
            _ = signals.unread(state.activity,available:state.readStateAvailable,looking:true,now:Date())
        }
        if value { lastPage = target }
        panel.acceptsMouseMovedEvents = value
        state.waitingForList = showingList
        if !showingList && !verify { state.activity = state.activity.compact }
        if target == .reminders { nextHandoff = .distantPast }
        panel.hasShadow = value
        if let monitor = hideToken { NSEvent.removeMonitor(monitor); hideToken = nil }
        view.hint = nil
        paint()
        if value {
            panel.makeKey()
            observeNews(at:Date())
            hideToken = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
                self?.expand(false)
            }
            lastSessionCheck = .distantPast
            tick()
        } else if panel.isKeyWindow {
            panel.resignKey()
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        if didExpand && !menuOpen { expand(false) }
    }
    private func present(_ menu:NSMenu,from button:TouchTarget) {
        guard !menuOpen else { return }
        menuOpen = true
        menu.popUp(positioning:nil,at:NSPoint(x:button.bounds.minX,y:button.bounds.maxY+3),in:button)
        menuOpen = false
        if didExpand { panel.makeKey() }
    }
    private func makeVisibilityMenu() -> NSMenu {
        let menu = NSMenu(title:view.visibilityButton.label)
        func add(_ title:String, _ detail:String, _ symbol:String, _ action:Selector, key:String = "") {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:key)
            item.target = self
            item.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            item.toolTip = detail
            if #available(macOS 14.4, *) { item.subtitle = detail }
        }
        add(tr("隐藏刘海","Hide notch"),tr("点菜单栏的眼睛恢复","Click the eye in the menu bar to restore"),
            "eye.slash",#selector(hideNotch))
        menu.addItem(.separator())
        add(tr("退出 Codex 刘海","Quit Codex Notch"),tr("不影响 Codex 和正在运行的任务","Codex and your tasks keep running"),
            "power",#selector(quitFromMenu),key:"q")
        return menu
    }
    @objc private func quitFromMenu() { panel.quitTool?() }
    private func makeQuestionMenu(_ choices:[QuestionChoice])->NSMenu {
        let menu=NSMenu(title:tr("提问提醒","Question reminders"))
        for (index,choice) in choices.enumerated() {
            if index>0 && choice.ignored != choices[index-1].ignored {menu.addItem(.separator())}
            let action=choice.ignored ? tr("恢复提问提醒","Restore reminder"):tr("忽略本次提问","Ignore question")
            let time=choice.request.since.map {Readout.questionClock.string(from:$0)}
            let suffix=time.map{" · "+$0} ?? ""
            let title=action+suffix
            let unique=menu.item(withTitle:title) == nil ? title:title+" (\(index+1))"
            let item=menu.addItem(withTitle:unique,action:#selector(questionSelected(_:)),keyEquivalent:"")
            item.representedObject=choice
            item.target=self
        }
        return menu
    }
    @objc private func questionSelected(_ sender:NSMenuItem) {
        if let choice=sender.representedObject as? QuestionChoice {changeQuestion(choice)}
    }
    private func changeQuestion(_ choice:QuestionChoice) {
        guard page == .sessions else {return}
        guard questions.perform(choice,on:&state.activity) else {
            flash(tr("该提问的状态已更新","Question status changed"))
            return
        }
        paint()
        flash(choice.ignored ? tr("已恢复提问提醒","Reminder restored")
                             : tr("已忽略，右键该行可恢复","Ignored. Right-click the row to undo."))
    }
    @objc private func toggleFireworks() {
        guard !verify else { return }
        automaticFireworks.toggle()
        resetReplies()
        flash(automaticFireworks ? tr("已开启自动播放","Autoplay on") : tr("已关闭自动播放","Autoplay off"))
        paint()
        if automaticFireworks { tick() }
    }
    @objc private func previewFireworks() {
        if fireworks.playing { fireworks.stop(); paint(); return }
        guard !idle, !verify else { return }
        if fireworks.reduced { flash(tr("系统已开启减少动态效果","Reduce Motion is on")); return }
        if fireworks.play(effect:effect,manual:true,failure:{ [weak self] in
            guard let self, !self.idle else { return }
            self.expand(true)
            self.flash(tr("特效渲染不可用","Rendering unavailable"))
        }) { expand(false) }
        else { flash(tr("特效暂不可用","Effect unavailable")) }
    }
    @objc private func toggleIndicators() {
        guard !verify else { return }
        animateIndicators.toggle()
        UserDefaults.standard.set(!animateIndicators,forKey:"v18.disableIndicatorMotion")
        flash(animateIndicators ? (fireworks.reduced ? tr("系统已开启减少动态效果","Reduce Motion is on") : tr("已开启数字动效","Indicator motion on")) : tr("刘海数字保持静止","Indicator motion off"))
        paint()
    }
    private func suspendIndicators() {
        breathOrigin = nil
        view.left.clearHint()
        view.left.suspendMessage()
        view.right.suspendMessage()
        view.right.synchronize(breathing:false,origin:0,clearHint:true)
    }
    private func synchronizeIndicators() {
        let enabled = canAnimate
        view.left.synchronizeMessage(animated:enabled)
        view.right.synchronizeMessage(animated:enabled)
        let live = enabled && state.activity.sessions.contains(where:\.isRunning)
        if !live { breathOrigin = nil }
        else if breathOrigin == nil { breathOrigin = CACurrentMediaTime() }
        let origin = breathOrigin ?? 0
        // Starting, finishing and switching sessions never animate the quota.
        if !enabled || page == .reminders || (view.left.shownCue == .news && view.left.newsLight == nil) {
            view.left.clearHint()
        }
        view.right.synchronize(breathing:live,origin:origin,
                               clearHint:!enabled || page == .sessions || !state.readStateAvailable ||
                                state.activity.unreadCount == 0)
    }
    private func hintLeft(_ cue:QuotaCue) {
        if canAnimate && page != .reminders { view.left.hintOnce(cue) }
    }
    @objc private func motionPreferenceChanged() {
        resetReplies()
        paint()
        if !idle { tick() }
    }
    private func resetReplies() {
        monitorGeneration += 1
        lastReplyCheck = .distantPast
        fireworks.stop()
        activityQueue.async { [completion] in completion.reset() }
    }
    private func checkReplies(_ now: Date) {
        guard !verify, !checkingReplies, automaticFireworks, !fireworks.reduced else { return }
        let diff = now.timeIntervalSince(lastReplyCheck)
        guard diff >= 0.75 || diff < 0,
              let host = NSRunningApplication.runningApplications(withBundleIdentifier:HostLifetime.desktopID)
                .first(where: { !$0.isTerminated && $0.processIdentifier > 0 }) else { return }
        let pid = host.processIdentifier, launch = host.launchDate, generation = monitorGeneration
        checkingReplies = true
        lastReplyCheck = now
        activityQueue.async { [weak self] in
            guard let self else { return }
            let play = self.completion.poll(store:self.store,now:Date(),pid:pid,launch:launch)
            DispatchQueue.main.async {
                self.checkingReplies = false
                guard play, !self.idle, !self.avoiding, !host.isTerminated, self.automaticFireworks,
                      generation == self.monitorGeneration else { return }
                self.fireworks.play(effect:self.effect)
            }
        }
    }
    private func concealPanel() {
        suspendIndicators()
        fireworks.stop()
        panel.orderOut(nil)
    }
    private func avoid() {
        guard !avoiding else { return }
        expand(false)
        briefHideTimer = Timer.scheduledTimer(withTimeInterval:10,repeats:false) { [weak self] _ in
            self?.restoreNotch()
        }
        concealPanel()
    }
    @objc private func hideNotch() {
        guard !avoiding else { return }
        let bar = NSStatusBar.system
        let item = bar.statusItem(withLength:NSStatusItem.squareLength)
        let label = tr("显示 Codex 刘海","Show Codex Notch")
        guard let button = item.button, let image = NSImage(systemSymbolName:"eye",accessibilityDescription:label) else {
            bar.removeStatusItem(item)
            lifetime.hiddenForHost = false
            flash(tr("无法添加菜单栏图标","Menu bar icon unavailable"))
            return
        }
        image.isTemplate = true
        button.image = image
        button.setAccessibilityLabel(label)
        button.toolTip = label
        button.target = self
        button.action = #selector(restoreNotch)
        expand(false)
        restoreItem = item
        lifetime.hiddenForHost = true
        concealPanel()
    }
    private func clearHideControls() {
        briefHideTimer?.invalidate()
        briefHideTimer = nil
        if let item = restoreItem {
            NSStatusBar.system.removeStatusItem(item)
            restoreItem = nil
        }
    }
    @objc private func restoreNotch() {
        guard avoiding else { return }
        clearHideControls()
        lifetime.hiddenForHost = false
        // Reveal only the two indicators. Never pop open a list of thread names.
        state.now = Date()
        reposition()
        tick()
    }
    private func jump(to session: Session) {
        guard !verify else {framesOK=false;return}
        guard let url = session.link, NSWorkspace.shared.open(url) else {
            view.hint = tr("无法打开此会话","Couldn’t open this thread")
            return
        }
        expand(false)
    }
    private func paint() {
        guard let p = placement, !avoiding, !idle else { return }
        let frame = p.frame(page:page,rows:state.rowCount)
        view.preferences.snapshot = snapshot
        view.preferences.effect = effect
        view.preferences.library = library
        view.preferences.indicators = animateIndicators
        view.preferences.autoPlay = automaticFireworks
        view.preferences.playing = fireworks.playing
        view.preferences.reduced = fireworks.reduced
        if panel.frame != frame { panel.setFrame(frame,display:false) }
        view.render(state,at:p,page:page)
        synchronizeIndicators()
        panel.displayIfNeeded()
    }
    private func tick() {
        guard !idle else { return }
        let now = Date()
        checkReplies(now)
        let previous = state.visibleQuota
        let wasStale = state.stale
        state.now = now
        observeNews(at:now)
        if didExpand || previous != state.visibleQuota || wasStale != state.stale ||
            view.left.attention != view.preferences.attention(at:now) ||
            view.left.newsLight != view.preferences.newsLight(at:now) { paint() }
        if let cue = signals.cards(snapshot,now:now) { hintLeft(cue) }
        if now >= nextRequest || now < lastRequest.addingTimeInterval(-2) { readQuota() }
        if !verify {
            if now >= nextHandoff { readShared(now) }
            if view.preferences.cardAlerts && now >= dailyCheck {
                dailyCheck = CardPlan.nextCheck(after:now)
                if let snapshot, (0...150).contains(now.timeIntervalSince(snapshot.checked)), snapshot.cards != nil {
                    notifications?.update(snapshot,now:now,force:true)
                } else { readQuota() }
            }
            refreshNews()
        }
        let since = now.timeIntervalSince(lastSessionCheck)
        let fast = didExpand || !state.activity.running.isEmpty || state.activity.unreadCount > 0
        if !reading && (since >= (fast ? 0.8 : 1.8) || since < 0) {
            lastSessionCheck = now
            readActivity()
        }
    }
    private func readActivity() {
        reading = true
        let running = NSRunningApplication.runningApplications(withBundleIdentifier:HostLifetime.desktopID)
            .filter{!$0.isTerminated && $0.processIdentifier>0}
        let host = running.min{($0.launchDate ?? .distantFuture)<($1.launchDate ?? .distantFuture)}
        let launch=host?.launchDate, pid=host?.processIdentifier
        let expanded = showingList
        activityQueue.async { [weak self] in
            guard let self else { return }
            let now=Date()
            let hints=self.sshActivity.poll(now:now,pid:pid,launch:launch)
            let result = try? self.store.read(now:now,desktopLaunch:launch,desktopClosed:pid==nil,
                                              expanded:expanded,sshRuns:hints)
            let marksAvailable = self.store.readStateAvailable
            DispatchQueue.main.async {
                self.reading = false
                // Ignore an in-flight compact read after opening, or vice versa.
                guard expanded == self.showingList else {
                    if !self.idle { self.readActivity() }
                    return
                }
                let before = self.state.activity
                let previousAvailability = self.state.readStateAvailable
                let waiting = self.state.waitingForList
                if let sessions = result {
                    self.state.activity = self.questions.display(sessions)
                    self.state.readStateAvailable = marksAvailable
                    self.state.waitingForList = false
                    self.lastGood = Date()
                } else if Date().timeIntervalSince(self.lastGood) > 6 {
                    self.state.activity = .unavailable
                    self.state.waitingForList = false
                }
                if waiting != self.state.waitingForList || before != self.state.activity ||
                    previousAvailability != self.state.readStateAvailable { self.paint() }
                if result != nil && !self.idle,
                   self.signals.needsInput(self.state.activity,now:Date()),self.canAnimate {
                    self.view.right.signalInput()
                }
                if result != nil && !self.idle,
                   self.signals.unread(self.state.activity,available:marksAvailable,looking:self.page == .sessions,now:Date()),
                   self.canAnimate {
                    self.view.right.messageLight.ripple()
                }
                if case .ready = before, case .ready = self.state.activity,
                   before.liveIDs != self.state.activity.liveIDs,
                   Date().timeIntervalSince(self.snapshot?.checked ?? self.lastRequest)>60,
                   self.snapshot?.shared != true {
                    self.readQuota()
                }
            }
        }
    }
    private func readQuota(manual: Bool = false) {
        guard !state.refreshing else { return }
        let now = Date()
        if manual && now.timeIntervalSince(lastRequest) < 4 { return }
        lastRequest = now
        state.refreshing = true
        paint()
        quotaQueue.async { [weak self] in
            guard let self else { return }
            let result = self.client.fetch()
            DispatchQueue.main.async {
                let time = Date()
                self.state.now = time
                self.state.refreshing = false
                switch result {
                case .success(let q):
                    self.apply(q,now:time)
                case .failure(let reason):
                    self.state.problem = reason
                    if [.noWeeklyWindow,.notSignedIn,.expired].contains(reason) {
                        self.state.weekly = nil
                        self.snapshot = nil
                        if reason == .notSignedIn && self.view.preferences.cardAlerts { self.notifications?.clearCards() }
                    }
                    self.nextRequest = time.addingTimeInterval(120)
                }
                self.paint()
            }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        clearHideControls()
        lifetime.stop()
        publicFeed.stop()
        fireworks.stop()
        timer?.invalidate()
        client.cancel()
        if let handle = hideToken { NSEvent.removeMonitor(handle) }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    private var framesOK = false
    // Only used by the local verification launch. Deliver synthetic clicks to our own
    // panel, with no real session titles in the expanded view and no system input.
    private func testPress(_ control: TouchTarget) {
        let location = control.convert(NSPoint(x: control.bounds.midX, y: control.bounds.midY), to:nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with:type,location:location,modifierFlags:[],
                                             timestamp:ProcessInfo.processInfo.systemUptime,
                                             windowNumber:panel.windowNumber,context:nil,
                                             eventNumber:1,clickCount:1,pressure:1) {
                panel.sendEvent(event)
            }
        }
    }
    private func verifyFrames() {
        guard let p = placement else { finishCheck(); return }
        let frame = panel.frame
        let l = frame.minX + view.left.frame.maxX
        let r = frame.minX + view.right.frame.minX
        let matches = abs(frame.maxY-p.top)<0.51 && abs(l-(p.mid-p.cutout/2))<0.51 && abs(r-(p.mid+p.cutout/2))<0.51
        framesOK = matches && panel.isVisible
        print("panel visible=\(panel.isVisible), placement=\(frame), cutout=\(l)...\(r), matches=\(framesOK)")
        let saved = state.activity
        let savedSidebar = state.readStateAvailable
        state.readStateAvailable=true
        let lastIndex = Readout.recentLimit
        var items = (0...lastIndex).map { i in
            Session(id:String(format:"00000000-0000-4000-8000-%012x",i),name:tr("会话示例 \(i+1)","Sample thread \(i+1)"),
                    project:"demo",started:state.now,updated:state.now,status:i == 1 ? .running : .completed,
                    readMarker:i == lastIndex ? .unread : .read)
        }
        state.activity = .ready(items)
        paint()
        let expectedWave = canAnimate
        let activeRight = view.right.breathAnimation
        let activeLeft = view.left.breathAnimation
        let independent = (activeRight != nil) == expectedWave &&
            (view.right.spinAnimation != nil) == expectedWave && view.left.spinAnimation == nil &&
            activeLeft == nil && view.left.layer?.animation(forKey:Wing.hintKey) == nil
        let lamp=view.right.messageLight
        let liveLamp=lamp.kind == .unread && lamp.attached && (lamp.breathing != nil) == expectedWave
        lamp.ripple()
        let waves=(lamp.rippling != nil)==expectedWave
        let setting = animateIndicators
        animateIndicators = false
        synchronizeIndicators()
        let muted = view.left.breathAnimation == nil && view.right.spinAnimation == nil &&
            view.right.breathAnimation == nil && lamp.attached && lamp.breathing==nil && lamp.rippling==nil
        animateIndicators = setting
        synchronizeIndicators()
        testPress(view.left)
        let leftOK = page == .reminders && view.recent.isHidden && !view.reminders.isHidden &&
            view.reminders.effects.count == CompletionEffect.scenes.count &&
            view.reminders.shelf.visibleChoices.count == library.visible.count
        testPress(view.left)
        let foldedOK = !didExpand && panel.frame == frame
        testPress(view.right)
        let rightOK = page == .sessions && view.reminders.isHidden && !view.recent.isHidden
        testPress(view.left)
        let switched = page == .reminders && view.recent.rows.isEmpty
        testPress(view.right)
        let switchBack = page == .sessions && view.reminders.isHidden
        print("split: left=\(leftOK), folded=\(foldedOK), right=\(rightOK), switching=\(switched && switchBack), cardData=\(snapshot?.cards != nil)")
        framesOK = framesOK && leftOK && foldedOK && rightOK && switched && switchBack
        let opened = didExpand && panel.frame.height > p.height && abs(panel.frame.maxY - p.top)<0.51
        let visible = min(p.maxListRows,items.count)
        let unified = view.recent.shownRange == "1–\(visible) / \(items.count)" && state.activity.counter == "1"
            && view.recent.rows[0]?.showingProgress == false && view.recent.rows[1]?.showingProgress == true
        print("single list: initial=\(view.recent.shownRange), mixed=\(unified)")
        let blue = Ink.activity(state.activity) == Ink.sky && view.recent.unread.count == 1
        testPress(view.recent.unread)
        let located = view.recent.rows[lastIndex]?.entry.isUnread == true && view.recent.list.contentView.bounds.minY > 0
        items[1].pending=[WaitRequest(kind:.input,id:"simulated",since:state.now)]
        state.activity = .ready(items)
        paint()
        testPress(view.recent.waiting)
        let paused = view.recent.waiting.count == 1 && view.recent.rows[1]?.located == true &&
            view.recent.rows[1]?.showingProgress == false && view.right.spinAnimation == nil &&
            state.activity.counter == "1" && Ink.activity(state.activity) == Ink.waiting && lamp.kind == .unread
        items[lastIndex].status = .running
        state.activity = .ready(items)
        paint()
        let mixed = state.activity.display == .mixed && state.activity.counter == "2" &&
            (view.right.spinAnimation != nil) == expectedWave && view.recent.unread.count == 1 &&
            view.left.breathAnimation == nil
        items[1].pending=[]
        items[lastIndex].status = .completed
        state.activity = .ready(items)
        paint()
        let answered = view.recent.waiting.isHidden && view.recent.rows[1]?.showingProgress == true &&
            state.activity.display == .running && view.right.inputAnimation == nil
        print("input: stopped+locatable=\(paused), mixed=\(mixed), resumed=\(answered)")
        framesOK = framesOK && paused && mixed && answered
        // Send an actual panel click. Verification uses in-memory preferences
        // and synthetic rows, and cannot follow a chat link even on a mis-hit.
        let first=WaitRequest(kind:.input,id:"demo/one",since:state.now.addingTimeInterval(-139),nonblocking:true)
        let second=WaitRequest(kind:.input,id:"demo/two",since:state.now,nonblocking:true)
        items[1].pending=[first]
        items[lastIndex].status = .running
        state.activity=questions.display(items)
        paint()
        if let button=view.recent.rows[1]?.ignoreButton,!button.isHidden {testPress(button)}
        let questionMuted=state.activity.display == .running && state.activity.counter=="2" &&
            state.activity.pendingCount==0 && view.recent.waiting.isHidden && view.recent.rows[1]?.ignoreButton.isHidden==true &&
            state.activity==questions.display(items) && view.right.inputAnimation==nil && lamp.kind == .unread
        items[1].pending.append(second)
        state.activity=questions.display(items)
        paint()
        let again=state.activity.pendingCount==1 && view.recent.rows[1]?.entry.pending==[second]
        let menu=makeQuestionMenu(state.activity.sessions[1].questionChoices)
        if let undo=menu.items.last {questionSelected(undo)}
        let restored=state.activity.sessions[1].pending.count==2 && questions.display(items) == .ready(items)
        print("async question: ignored=\(questionMuted), next=\(again), restored=\(restored)")
        framesOK = framesOK && questionMuted && again && restored
        items[1].pending=[]
        items[lastIndex].status = .completed
        items[1].status = .completed
        state.activity = .ready(items)
        paint()
        testPress(view.right)
        let closed = !didExpand && panel.frame == frame && view.recent.rows.isEmpty
        print("panel event check: opened=\(opened), closed=\(closed)")
        let gold = state.activity.counter == "0" && Ink.activity(state.activity) == Ink.unread && lamp.kind == .unread
        let steady = view.left.breathAnimation == nil && view.right.spinAnimation == nil &&
            view.right.breathAnimation == nil
        print("indicators: activityOnly=\(independent), control=\(muted), idle=\(steady)")
        framesOK = framesOK && independent && muted && steady
        items[lastIndex].readMarker = .read
        state.activity = Activity.ready(items).compact
        paint()
        let gray = state.activity.counter == "0" && Ink.activity(state.activity) == Ink.dim
        let cleared = view.right.messageKind==nil && (lamp.fading || !lamp.attached)
        print("message light: running=\(liveLamp), waves=\(waves), static=\(muted), clear=\(cleared)")
        framesOK = framesOK && liveLamp && waves && cleared
        state.readStateAvailable=savedSidebar
        print("unread: sidebar=\(state.readStateAvailable), blue=\(blue), locate=\(located), gold=\(gold), gray=\(gray)")
        if didExpand { expand(false) }
        state.activity = saved
        paint()
        let visibilityOK = verifyVisibility()
        framesOK = framesOK && visibilityOK
        let effects = verifyFireworks()
        print("fireworks resources and Metal render=\(effects)")
        framesOK = framesOK && opened && closed && unified && effects && blue && located && gold && gray
        if !state.refreshing { finishCheck() }
    }
    private func verifyVisibility() -> Bool {
        // Exercise the same native menu and status button as an ordinary launch.
        guard verify, !didExpand, !avoiding, panel.isVisible else { return false }
        let menu = makeVisibilityMenu()
        guard menu.items.count == 3, menu.items[1].isSeparatorItem else { return false }
        testPress(view.left)
        menu.performActionForItem(at:0)
        reposition()
        let hidden = !panel.isVisible && !didExpand && restoreItem != nil && !canAnimate
        guard let button = restoreItem?.button, let action = button.action else { return false }
        let clicked = NSApp.sendAction(action,to:button.target,from:button)
        let eye = clicked && panel.isVisible && !didExpand && !avoiding && restoreItem == nil
        avoid()
        let pending = briefHideTimer
        let timed = !panel.isVisible && pending?.isValid == true && restoreItem == nil
        _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        hideNotch()
        let separate = pending?.isValid == false && restoreItem != nil && !panel.isVisible
        _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        let finder = !avoiding && panel.isVisible && !didExpand
        let original = panel.quitTool
        var routed = false
        panel.quitTool = { routed = true }
        menu.performActionForItem(at:2)
        panel.quitTool = original
        print("visibility: hidden=\(hidden), eye=\(eye), brief=\(timed && separate), Finder=\(finder), quit=\(routed)")
        return hidden && eye && timed && separate && finder && routed
    }
    private func verifyFireworks() -> Bool {
        guard let assets = Bundle.main.resourceURL?.appendingPathComponent("Fireworks"),
              let engine = try? FireworkRenderer(resources:assets) else { return false }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:640,height:416,mipmapped:false)
        desc.usage = .renderTarget
        guard let target = engine.device.makeTexture(descriptor:desc) else { return false }
        for style in CompletionEffect.scenes {
            let icon = assets.appendingPathComponent("Thumbnails/"+style.rawValue+".png")
            guard NSImage(contentsOf:icon) != nil,
                  let command = engine.render(to:target,at:4.64,effect:style) else { return false }
            command.waitUntilCompleted()
            guard command.status == .completed else { return false }
        }
        var deck = EffectDeck()
        let rotation = Set(CompletionEffect.scenes.map { _ in deck.take(.random) })
        print("verified Metal scenes=\(CompletionEffect.scenes.count), shuffle covers=\(rotation.count)")
        return engine.count > 10000 && rotation == Set(CompletionEffect.scenes)
    }
    private func finishCheck() {
        let readable: Bool
        if case .ready = state.activity { readable = true } else { readable = false }
        verified = framesOK && readable && state.visibleQuota != nil
        print("bundle=\(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") ?? "?"), defaultEffect=\(effect.name), cardAlerts=\(UserDefaults.standard.bool(forKey:"v17.enable.cards")), newsAlerts=\(UserDefaults.standard.bool(forKey:"v17.enable.news")), availableCards=\(snapshot?.cards?.count ?? -1)")
        print("activity=\(state.activity.caption), count=\(state.activity.running.count), quota=\(state.quotaLabel), pass=\(verified)")
        NSApp.terminate(nil)
    }
}

// MARK: - The left-hand panel

private extension AppController {
    func flash(_ text:String) {
        hintCounter += 1
        let ticket = hintCounter
        view.hint = text
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in
            guard let self, self.hintCounter == ticket, self.view.hint == text else { return }
            self.view.hint = nil
        }
    }
    func select(_ choice:CompletionEffect) {
        guard !verify else { return }
        effect = choice
        UserDefaults.standard.set(choice.rawValue,forKey:"v17.effect")
        flash(tr("已选「\(choice.name)」","Selected \(choice.name)"))
        paint()
    }
    func switchShuffle() {
        if effect == .random {
            let old = CompletionEffect.restored(UserDefaults.standard.string(forKey:"v19.lastFixed"))
            select(library.available(old == .random ? .fireworks:old))
        } else {
            if !verify { UserDefaults.standard.set(effect.rawValue,forKey:"v19.lastFixed") }
            select(.random)
        }
    }
    func manage(_ button:EffectChoice) {
        guard !verify, page == .reminders, !menuOpen else {return}
        let menu = NSMenu(title:tr("管理特效","Manage effects"))
        menu.autoenablesItems=false
        let remove=menu.addItem(withTitle:tr("从列表移除「\(button.style.name)」","Hide \(button.style.name)"),action:#selector(changeLibrary(_:)),keyEquivalent:"")
        remove.representedObject=button.style.rawValue
        remove.target=self
        remove.isEnabled=library.visible.count>1
        if !library.hidden.isEmpty {
            menu.addItem(.separator())
            menu.addItem(withTitle:tr("恢复已移除的特效","Restore hidden effects"),action:nil,keyEquivalent:"").isEnabled=false
            for style in CompletionEffect.scenes where library.hidden.contains(style) {
                let item=menu.addItem(withTitle:style.name,action:#selector(changeLibrary(_:)),keyEquivalent:"")
                item.target=self
                item.representedObject=style.rawValue
            }
        }
        present(menu,from:button)
    }
    @objc func changeLibrary(_ sender:NSMenuItem) {
        guard !verify,let raw=sender.representedObject as? String,
              let style=CompletionEffect(rawValue:raw),style != .random else {return}
        let removed=library.hidden.contains(style)
        if removed {library.restore(style)} else {library.hide(style)}
        UserDefaults.standard.set(library.encoded,forKey:"v19.hidden")
        fireworks.library=library
        if library.available(effect) != effect {
            effect=library.available(effect)
            UserDefaults.standard.set(effect.rawValue,forKey:"v17.effect")
        }
        flash(removed ? tr("已恢复「\(style.name)」","Restored \(style.name)"):tr("已移除「\(style.name)」","Hid \(style.name)"))
        paint()
    }
    func configureReminders() {
        let controls = view.reminders
        effect=library.available(effect)
        fireworks.library=library
        view.motion.invoke = { [weak self] in self?.toggleIndicators() }
        controls.shuffle.invoke = { [weak self] in self?.switchShuffle() }
        controls.preview.invoke = { [weak self] in self?.previewFireworks() }
        controls.autoToggle.invoke = { [weak self] in self?.toggleFireworks() }
        controls.cards.invoke = { [weak self] in self?.showCards() }
        controls.news.invoke = { [weak self] in self?.showNews() }
        for choice in controls.effects {
            let style = choice.style
            choice.invoke = { [weak self] in self?.select(style) }
            choice.secondary = { [weak self,weak choice] in
                if let choice {self?.manage(choice)}
            }
        }
        guard !verify else { return }
        view.preferences.receipts=NewsReceipts(ids:UserDefaults.standard.stringArray(forKey:NewsReceipts.key) ?? [])
        let service = NotchNotifications()
        notifications = service
        service.onOpen = { [weak self] in
            self?.restoreNotch()
            self?.show(.reminders)
        }
        service.onFreshPost = { [weak self] in self?.hintLeft(.news) }
        service.onError = { [weak self] text in self?.flash(text) }
        view.preferences.cardAlerts = service.enabled(.cards)
        view.preferences.newsAlerts = service.enabled(.news)
        controls.cardToggle.invoke = { [weak self] in
            self?.notifications?.toggle(.cards) { value in
                guard let self else { return }
                self.view.preferences.cardAlerts = value
                if value {
                    self.flash(tr("提前 7 天和 3 天提醒","Remind 7 and 3 days before expiry"))
                    self.readQuota(manual:false)
                }
                self.paint()
            }
        }
        controls.newsToggle.invoke = { [weak self] in
            self?.notifications?.toggle(.news) { value in
                guard let self else { return }
                self.view.preferences.newsAlerts = value
                if value { self.refreshNews() } else { self.resetNews() }
                self.paint()
            }
        }
        publicFeed.changed = { [weak self] post,date,source in
            guard let self, self.view.preferences.newsAlerts else { return }
            self.state.now = Date()
            self.view.preferences.fetching = false
            self.view.preferences.newsChecked = date
            self.view.preferences.newsSource = source
            self.view.preferences.latest = post
            if let post { self.notifications?.notify(post) }
            self.paint()
            self.observeNews(at:Date())
        }
        checkPermission()
    }
    func checkPermission() {
        notifications?.checkPermission { [weak self] in
            self?.view.preferences.newsAlerts = false
            self?.view.preferences.cardAlerts = false
            self?.resetNews()
            self?.paint()
        }
    }
    func resetNews() {
        publicFeed.stop()
        view.preferences.latest = nil
        _ = view.preferences.receipts.observe(nil,displayed:false,now:Date())
        view.preferences.newsSource = nil
        view.preferences.newsChecked = nil
        view.preferences.fetching = false
    }
    func refreshNews(force:Bool = false) {
        guard !verify,!idle,view.preferences.newsAlerts else { return }
        if publicFeed.check(at:Date(),force:force) { view.preferences.fetching = true }
    }
    func showCards() {
        let menu = NSMenu(title:tr("重置卡","Reset credits"))
        menu.autoenablesItems = false
        func info(_ label:String) { menu.addItem(withTitle:label,action:nil,keyEquivalent:"").isEnabled = false }
        info(tr("当地时间 · 只读，不自动兑换","Local time · View only. No automatic redemption."))
        if let cards = view.preferences.inventory(at:Date()) {
            if cards.isEmpty { info(tr("暂无可用重置卡","No credits available")) }
            for (index,card) in cards.enumerated() {
                menu.addItem(.separator())
                let heading = cards.count > 1 ? tr("第 \(index+1) 张 · ","Credit \(index+1) · ") : ""
                if let expiry = card.expires {
                    let dateText=ReminderPresentation.stamp.string(from:expiry)
                    info(heading+tr("\(dateText) 到期","Expires \(dateText)"))
                    for days in [7,3] {
                        let date = expiry.addingTimeInterval(Double(-days*86400))
                        let suffix = date <= Date() ? tr("（已过）"," (past)") : (view.preferences.cardAlerts ? "" : tr("（未开启）"," (off)"))
                        info(tr("提前 \(days) 天　","\(days) days before · ")+ReminderPresentation.stamp.string(from:date)+suffix)
                    }
                } else { info(heading+tr("到期时间未提供","No expiry reported")) }
            }
        } else { info(tr("重置卡数据暂不可用","Reset credit data unavailable")) }
        menu.addItem(.separator())
        info(tr("开启后每天 10:10、14:10 核对","When on, checks daily at 10:10 and 14:10"))
        link(tr("打开官方用量页","Open usage settings"),URL(string:"https://chatgpt.com/settings/usage")!,menu)
        present(menu,from:view.reminders.cards)
    }
    private func saveNewsReceipts() {
        if !verify {UserDefaults.standard.set(view.preferences.receipts.ids,forKey:NewsReceipts.key)}
    }
    private func observeNews(at now:Date) {
        guard !verify else {return}
        let visible=page == .reminders && !avoiding && !idle && !view.reminders.isHidden &&
            panel.isVisible && panel.occlusionState.contains(.visible)
        let post=view.preferences.visiblePost(at:now)
        if view.preferences.receipts.observe(post,displayed:visible,now:now) {saveNewsReceipts()}
    }
    func showNews() {
        guard let post = view.preferences.visiblePost(at:Date()) else {
            let menu = NSMenu(title:tr("公开重置消息","Public reset news"))
            menu.autoenablesItems = false
            let heading = menu.addItem(withTitle:tr("开启后查公开来源，不上传账号信息","Uses public feeds when enabled. No account data is sent."),action:nil,keyEquivalent:"")
            heading.isEnabled = false
            link("Tibo · X",URL(string:"https://x.com/thsottiaux")!,menu)
            link(tr("Codex Reset · 每 10 分钟","Codex Reset · Every 10 minutes"),URL(string:"https://codex-reset.com/")!,menu)
            link(tr("Codex Radar · 每 30 分钟","Codex Radar · Every 30 minutes"),URL(string:"https://codexradar.com/#tibo")!,menu)
            present(menu,from:view.reminders.news)
            return
        }
        if NSWorkspace.shared.open(post.url) {
            if view.preferences.receipts.markRead(post,now:Date()) {saveNewsReceipts()}
            expand(false)
        }
    }
    func link(_ title:String, _ url:URL, _ menu:NSMenu) {
        let item = menu.addItem(withTitle:title+" ↗",action:#selector(openLink(_:)),keyEquivalent:"")
        item.target = self
        item.representedObject = url
    }
    @objc func openLink(_ sender:NSMenuItem) {
        guard let url = sender.representedObject as? URL, url.scheme == "https" else { return }
        if NSWorkspace.shared.open(url) { expand(false) }
    }

    func apply(_ sample:QuotaSnapshot, now:Date) {
        if let prior = snapshot?.scope, prior != sample.scope, view.preferences.cardAlerts {
            notifications?.clearCards()
        }
        snapshot = sample
        state.weekly = sample.weekly
        state.problem = sample.weekly == nil ? .noWeeklyWindow : nil
        let until = sample.checked.addingTimeInterval(300)
        nextRequest = min(until,sample.weekly?.resets?.addingTimeInterval(2) ?? .distantFuture)
        if view.preferences.cardAlerts { notifications?.update(sample,now:now) }
    }
    func readShared(_ now:Date) {
        nextHandoff = now.addingTimeInterval(20)
        guard !checkingHandoff,!state.refreshing,let sample = snapshot,let scope = sample.scope else { return }
        checkingHandoff = true
        quotaQueue.async { [weak self] in
            let value = QuotaSnapshot.cached(scope:scope,after:sample.checked,now:Date())
            DispatchQueue.main.async {
                guard let self else { return }
                self.checkingHandoff = false
                guard !self.idle,!self.state.refreshing,let value,let current = self.snapshot,
                      scope == current.scope, value.checked > current.checked else { return }
                self.apply(value,now:Date())
                self.paint()
            }
        }
    }
}
