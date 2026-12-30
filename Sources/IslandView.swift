import AppKit

final class MotionButton:TouchTarget {
    private(set) var on=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        identify(tr("数字动效","Indicator motion"))
        setAccessibilityRole(.checkBox)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func refresh(_ enabled:Bool) {
        on=enabled
        setAccessibilityValue(NSNumber(value:enabled))
        let tip=enabled ? tr("数字动效已开启，点击关闭","Indicator motion is on. Click to turn it off.")
                        : tr("数字动效已关闭，点击开启","Indicator motion is off. Click to turn it on.")
        if toolTip != tip {toolTip=tip}
        setAccessibilityHelp(tr("控制呼吸、旋转和闪动。关闭后保留静态标记，不影响完成特效和通知。",
                                "Toggle pulsing, rotation and light signals. Static markers, completion effects and alerts stay available."))
        needsDisplay=true
    }
    override func draw(_ rect:NSRect) {
        let shade=on ? Ink.mint:Ink.soft
        Ink.box(bounds.insetBy(dx:1,dy:1),7,pressed ? Ink.hover:shade.withAlphaComponent(hot ? 0.24:(on ? 0.15:0.09)))
        Ink.symbol("sparkles",center:NSPoint(x:bounds.midX,y:bounds.midY),size:13.5,color:hot ? Ink.white:shade)
    }
}

final class IslandView: FlippedView {
    let left = Wing(.quota)
    let right = Wing(.activity)
    var preferences = ReminderPresentation()
    let reminders:ReminderView
    let motion = MotionButton(frame:.zero)
    let visibilityButton = Action(tr("隐藏与退出","Hide or quit"), symbol:"eye.slash",
                                  hint:tr("隐藏刘海或退出小工具","Hide the notch or quit Codex Notch"))
    let refresh = Action(tr("刷新周额度","Refresh usage"), symbol:"arrow.clockwise", hint:tr("通过本机 Codex 刷新周额度","Check weekly usage with the local Codex client"))
    let fold = Action(tr("收起","Collapse"), symbol:"chevron.up", hint:tr("收起详情","Collapse the panel"))
    let clear = Action(tr("避让 10 秒","Hide 10s"),hint:tr("暂时让出菜单栏，10 秒后恢复","Hide the panel for 10 seconds"))
    let quit = Action(tr("退出","Quit"), hint:tr("退出刘海小工具，不影响 Codex","Quit Codex Notch and leave Codex running"))
    let recent = RecentView(frame:.zero)
    private var readout = Readout()
    private var strip: CGFloat = 32
    private var unfolded = false
    var openThread: ((Session) -> Void)?
    var hint: String? { didSet { needsDisplay = true } }
    override init(frame: NSRect) {
        let bundleAssets = Bundle.main.resourceURL?.appendingPathComponent("Fireworks/Thumbnails")
        let art = Bundle.main.bundleURL.pathExtension == "app" ? bundleAssets :
            URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Assets/Thumbnails")
        reminders = ReminderView(art:art)
        super.init(frame:frame)
        appearance = NSAppearance(named: .darkAqua)
        visibilityButton.setAccessibilityRole(.menuButton)
        [left,right,motion,visibilityButton,refresh,fold,clear,quit,recent,reminders].forEach { addSubview($0) }
        recent.openThread = { [weak self] entry in self?.openThread?(entry) }
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    func render(_ state: Readout, at p: Placement, expanded: Bool) {
        render(state,at:p,page:expanded ? .sessions:.folded)
    }
    func render(_ state:Readout, at p:Placement, page:NotchPage) {
        let expanded = page.open
        readout = state
        unfolded = expanded
        strip = p.height
        let size = p.frame(page:page,rows:state.rowCount).size
        if frame.size != size { setFrameSize(size) }
        let w = size.width
        left.frame = NSRect(x:(w-p.width)/2, y:0, width:p.side, height:strip)
        right.frame = NSRect(x:w-(w-p.width)/2-p.side, y:0, width:p.side, height:strip)
        left.attention = preferences.attention(at:state.now)
        left.newsLight = preferences.newsLight(at:state.now)
        left.possibleReset = preferences.visiblePost(at:state.now)?.kind == .hint
        left.refresh(state)
        right.refresh(state)
        [visibilityButton,refresh,fold,clear,quit].forEach { $0.isHidden = !expanded }
        let enteringReminders = page == .reminders && reminders.isHidden
        if page != .reminders && !reminders.isHidden {reminders.shelf.suspend()}
        reminders.isHidden = page != .reminders
        recent.isHidden = page != .sessions
        motion.isHidden = page != .reminders
        if expanded {
            visibilityButton.frame = NSRect(x:w-111,y:strip+6,width:29,height:28)
            refresh.frame = NSRect(x:w-77,y:strip+6,width:29,height:28)
            fold.frame = NSRect(x:w-43,y:strip+6,width:29,height:28)
            clear.frame = NSRect(x:w-136,y:size.height-40,width:73,height:28)
            quit.frame = NSRect(x:w-56,y:size.height-40,width:44,height:28)
        }
        if page == .reminders {
            motion.frame=NSRect(x:w-145,y:strip+6,width:29,height:28)
            motion.refresh(preferences.indicators)
            reminders.frame = NSRect(x:19,y:strip+Placement.listTop,width:w-38,height:size.height-strip-Placement.listTop-Placement.footerHeight)
            reminders.update(preferences,now:state.now,reveal:enteringReminders)
        }
        if page == .sessions {
            recent.frame = NSRect(x:9,y:strip+Placement.listTop,width:w-18,height:p.listHeight(rows:state.rowCount))
            recent.update(state.listActivity,now:state.now)
        } else if !recent.rows.isEmpty {
            recent.update(.ready([]),now:state.now)
        }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        let out = NSBezierPath()
        let a: CGFloat = unfolded ? 7:4, b: CGFloat = unfolded ? 19 : 13
        // Reserve the black corners behind the lamp without widening the panel.
        let rim:CGFloat=4
        // Keep the two small hit areas in the same spot when the list opens.
        let inset = unfolded && left.frame.minX >= 30 ? left.frame.minX : 0
        let topLeft = NSPoint(x:inset,y:0)
        out.move(to:topLeft)
        out.line(to:NSPoint(x:w-inset,y:0))
        out.curve(to:NSPoint(x:w-inset-rim,y:a),controlPoint1:NSPoint(x:w-inset-rim*0.75,y:0),controlPoint2:NSPoint(x:w-inset-rim,y:a*0.35))
        if inset > 0 {
            out.line(to:NSPoint(x:w-inset-rim,y:strip-a))
            out.curve(to:NSPoint(x:w-inset,y:strip),controlPoint1:NSPoint(x:w-inset-rim,y:strip-2),controlPoint2:NSPoint(x:w-inset-rim*0.7,y:strip))
            out.line(to:NSPoint(x:w-a-b,y:strip))
            out.curve(to:NSPoint(x:w-a,y:strip+b),controlPoint1:NSPoint(x:w-a-b*0.38,y:strip),controlPoint2:NSPoint(x:w-a,y:strip+b*0.38))
        }
        out.line(to:NSPoint(x:w-a,y:h-b))
        out.curve(to:NSPoint(x:w-a-b,y:h),controlPoint1:NSPoint(x:w-a,y:h-b*0.38),controlPoint2:NSPoint(x:w-a-b*0.38,y:h))
        out.line(to:NSPoint(x:a+b,y:h))
        out.curve(to:NSPoint(x:a,y:h-b),controlPoint1:NSPoint(x:a+b*0.38,y:h),controlPoint2:NSPoint(x:a,y:h-b*0.38))
        if inset > 0 {
            out.line(to:NSPoint(x:a,y:strip+b))
            out.curve(to:NSPoint(x:a+b,y:strip),controlPoint1:NSPoint(x:a,y:strip+b*0.38),controlPoint2:NSPoint(x:a+b*0.38,y:strip))
            out.line(to:NSPoint(x:inset,y:strip))
            out.curve(to:NSPoint(x:inset+rim,y:strip-a),controlPoint1:NSPoint(x:inset+rim*0.7,y:strip),controlPoint2:NSPoint(x:inset+rim,y:strip-2))
        }
        out.line(to:NSPoint(x:inset+rim,y:a))
        out.curve(to:topLeft,controlPoint1:NSPoint(x:inset+rim,y:a*0.35),controlPoint2:NSPoint(x:inset+rim*0.75,y:0))
        out.close()
        NSColor.black.setFill()
        out.fill()
        guard unfolded else { return }
        NSGraphicsContext.saveGraphicsState()
        out.addClip()
        NSGradient(starting:.black, ending:NSColor(rgb:0x101114))?.draw(in:NSRect(x:0,y:strip,width:w,height:h-strip),angle:90)
        NSGraphicsContext.restoreGraphicsState()

        let q = Ink.quota(readout)
        let pad: CGFloat = 24
        let inside = w - 2*pad
        let firstButton:TouchTarget = motion.isHidden ? visibilityButton : motion
        Ink.text(reminders.isHidden ? "Codex" : tr("额度与提醒","Usage & alerts"),NSRect(x:pad,y:strip+5,width:max(0,firstButton.frame.minX-pad-8),height:30), Ink.type(17,.semibold),Ink.white)
        Ink.text(tr("本周剩余  "+readout.quotaLabel,readout.quotaLabel+" left this week"),NSRect(x:pad,y:strip+39,width:136,height:23),
                 Ink.type(13,.semibold,digits:true), q)
        Ink.text(readout.resetLabel,NSRect(x:pad+120,y:strip+39,width:inside-120,height:23),
                 Ink.type(12,.regular,digits:true), Ink.soft,.right)
        let progress = NSRect(x:pad,y:strip+68,width:inside,height:4)
        Ink.box(progress,2,Ink.rule)
        if let quota = readout.visibleQuota, quota.remaining > 0 {
            var filled = progress
            filled.size.width *= CGFloat(quota.remaining)/100
            Ink.box(filled,2,q)
        }
        Ink.box(NSRect(x:pad,y:h-52,width:inside,height:0.5),0,Ink.rule)
        let message = hint ?? (readout.stale && readout.visibleQuota != nil
            ? tr("额度暂未更新 · \(readout.freshness)","Stale · \(readout.freshness)") : tr("额度"+readout.freshness,readout.freshness))
        Ink.text(message, NSRect(x:pad,y:h-40,width:w-166,height:28), Ink.type(11.5,.regular,digits:true),
                 hint == nil && !readout.stale ? Ink.dim : Ink.amber)
    }
}
