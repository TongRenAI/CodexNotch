import AppKit
import QuartzCore

/// The row owns the click target, including the status symbol.
private final class RunningMark: FlippedView {
    override func hitTest(_ point:NSPoint) -> NSView? { nil }

    // AppKit can reset a view's backing-layer anchor during layout. Animate a
    // separate centered arc instead, so it can never orbit the view's corner.
    private let arc = CAShapeLayer()
    func updateMotion() {
        let spin = !isHidden && window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard spin, let layer else {
            if arc.superlayer != nil {
                arc.removeAllAnimations()
                arc.removeFromSuperlayer()
                needsDisplay = true
            }
            return
        }
        if arc.superlayer !== layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.frame = bounds
            arc.path = CGPath(ellipseIn:bounds.insetBy(dx:3,dy:3),transform:nil)
            arc.fillColor = nil
            arc.strokeColor = Ink.sky.cgColor
            arc.lineWidth = 2
            arc.lineCap = .round
            arc.strokeEnd = 0.71
            layer.addSublayer(arc)
            CATransaction.commit()
            needsDisplay = true
        }
        if arc.animation(forKey:"progress") == nil {
            let animation = CABasicAnimation(keyPath:"transform.rotation.z")
            animation.fromValue = -Double.pi / 2
            animation.toValue = 1.5 * Double.pi
            animation.duration = 1.15
            animation.repeatCount = .infinity
            arc.add(animation,forKey:"progress")
        }
    }
    override func draw(_ rect:NSRect) {
        let center = NSPoint(x:bounds.midX,y:bounds.midY)
        Ink.ring(center,6,arc.superlayer == nil ? 0.71 : 0,Ink.sky,thickness:2)
        Ink.box(NSRect(x:center.x-1.6,y:center.y-1.6,width:3.2,height:3.2),1.6,Ink.sky)
    }
}

/// A separate hit target keeps a local dismissal from opening the conversation.
final class IgnoreQuestionButton: TouchTarget {
    override var tracksOwnHover:Bool {false}
    var canPress:(()->Bool)?
    private var targets=[QuestionChoice]()
    private let captionFont=Ink.type(11,.medium)
    private var caption:String {tr("忽略本次提问","Ignore question")}
    func update(_ choices:[QuestionChoice],right:CGFloat) {
        if targets != choices {
            cancelPress()
            setHovered(false)
            targets=choices
            let help=tr("仅取消这次提问在刘海中的提醒，不会回答问题或停止任务。右键会话可恢复。",
                        "Hide this reminder in the notch only. No reply is sent and the task keeps running. Right-click the thread to restore it.")
            identify(choices.count>1 ? tr("选择要忽略的提问","Choose a question to ignore"):caption,tip:help)
            setAccessibilityHelp(help)
            needsDisplay=true
        }
        isHidden=choices.isEmpty
        guard !isHidden else {return}
        let width=Ink.width(caption,captionFont)+(choices.count>1 ? 31:17)
        frame=NSRect(x:right-width,y:18,width:width,height:22)
    }
    override func mouseDown(with event:NSEvent) {
        guard !isHidden,canPress?() != false,event.clickCount==1 else {cancelPress();return}
        super.mouseDown(with:event)
    }
    override func draw(_ rect:NSRect) {
        let tint=hot || pressed ? Ink.waiting:Ink.soft
        Ink.box(bounds.insetBy(dx:1,dy:1.5),6,tint.withAlphaComponent(pressed ? 0.25:(hot ? 0.17:0.11)))
        var title=bounds
        if targets.count>1 {
            title.size.width-=13
            Ink.symbol("chevron.down",center:NSPoint(x:bounds.maxX-11,y:bounds.midY),size:8,color:tint)
        }
        Ink.text(caption,title,captionFont,tint,.center)
    }
}

final class RecentRow: TouchTarget {
    // A moving row can enter the stationary cursor while the previous row still
    // thinks it is under the pointer. The viewport alone owns the hover state.
    override var tracksOwnHover: Bool { false }
    var canPress: (() -> Bool)? {didSet {ignoreButton.canPress=canPress}}
    let ignoreButton=IgnoreQuestionButton(frame:.zero)
    override func cancelPress() {
        super.cancelPress()
        ignoreButton.cancelPress()
    }
    override func setHovered(_ value:Bool) {
        super.setHovered(value)
        if !value {ignoreButton.setHovered(false)}
    }
    override func mouseDown(with event:NSEvent) {
        guard canPress?() != false,event.clickCount==1 else { cancelPress(); return }
        super.mouseDown(with:event)
    }
    private(set) var entry: Session
    private(set) var detail = ""
    var located=false {didSet{if located != oldValue {needsDisplay=true}}}
    private let progress = RunningMark(frame:NSRect(x:0,y:0,width:18,height:18))
    var showingProgress: Bool { !progress.isHidden }

    init(_ session:Session) {
        entry = session
        super.init(frame:.zero)
        progress.wantsLayer = true
        progress.setAccessibilityElement(false)
        addSubview(progress)
        ignoreButton.isHidden=true
        addSubview(ignoreButton)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func refresh(_ item:Session, now:Date) {
        let text:String
        if let prompt=item.waitingLabel {
            text=prompt+"  ·  "+(item.waitDuration(at:now) ?? tr("本轮 ","Turn ")+item.elapsed(at:now))
        } else {
            text=item.isRunning ? item.action.label+"  ·  "+item.elapsed(at:now) : item.timestamp(now:now)
        }
        let changed = item != entry || text != detail
        entry = item
        detail = text
        progress.frame.origin = NSPoint(x:bounds.width-24-9,y:bounds.midY-9)
        progress.isHidden = !item.executing
        progress.updateMotion()
        let end=bounds.width-42-(item.hostID == nil ? 0:22)-(item.isUnread ? 0:17)
        ignoreButton.update(item.questionChoices.filter{!$0.ignored},right:end)
        guard changed || toolTip == nil else { return }
        let source = item.hostLabel.map { "SSH · " + $0 + " · " } ?? ""
        let location = source + item.project + "  ·  " + item.shortID
        let statusLabel=item.waitingLabel ?? item.status.label
        let status = item.status == .indexedSSH ? tr("本机索引更新于 ","Local index updated at ") + text
            : statusLabel + (item.isRunning ? "" : "  ·  " + text)
        var tip = "\(item.title)\n\(location)\n\(status)  ·  \(item.readMarker.label)"
        if !item.ignoredQuestions.isEmpty {
            tip+=tr("\n右键可恢复已忽略的提问提醒","\nRight-click to restore ignored question reminders")
        }
        let label = tr("打开会话，\(item.title)，\(item.readMarker.label)，\(statusLabel)，\(text)，\(location)","Open \(item.title), \(item.readMarker.label), \(statusLabel), \(text), \(location)")
        // Do not recreate the hover target on every elapsed-time tick.
        if toolTip != tip { identify(label,tip:tip) }
        else { setAccessibilityLabel(label) }
        needsDisplay = true
    }
    override func draw(_ rect:NSRect) {
        if hot || pressed { Ink.box(bounds.insetBy(dx:5,dy:1),8,pressed ? Ink.rule : Ink.hover) }
        if located && entry.needsUser {
            Ink.box(bounds.insetBy(dx:5,dy:1),8,Ink.waiting.withAlphaComponent(0.095))
        }
        let icon = NSPoint(x:bounds.width-24,y:bounds.midY)
        let both = entry.hostID != nil && entry.isRunning
        let firstSymbol = icon.x - (both ? 22 : 0)
        let width = max(0,firstSymbol-34-(entry.isUnread ? 17 : 0))
        let title = NSRect(x:15,y:entry.isRunning ? 1 : 0,width:width,height:entry.isRunning ? 21 : bounds.height)
        let weight: NSFont.Weight = entry.isUnread ? .semibold : (entry.isRunning ? .medium : .regular)
        Ink.text(entry.title,title,Ink.type(13.5,weight),
                 entry.isRunning || entry.isUnread || hot ? Ink.white : NSColor(rgb:0xD3D5DB))
        if entry.isUnread {
            Ink.box(NSRect(x:firstSymbol-22.5,y:icon.y-3.5,width:7,height:7),3.5,Ink.unread)
        }
        if entry.hostID != nil {
            Ink.symbol("globe",center:NSPoint(x:firstSymbol,y:icon.y),size:13,color:Ink.sky)
        }
        switch entry.status {
        case .indexedSSH: break
        case .running:
            if entry.needsUser && !entry.executing {
                let approval=entry.pending.contains{$0.kind == .approval}
                Ink.symbol(approval ? "hand.raised.fill":"ellipsis.bubble",center:icon,size:14,color:Ink.waiting)
            }
            let space=ignoreButton.isHidden ? width:max(0,ignoreButton.frame.minX-21)
            Ink.text(detail,NSRect(x:15,y:20,width:space,height:17),
                     Ink.type(11,.regular,digits:true),entry.needsUser ? Ink.waiting:(entry.action.warning ? Ink.amber:Ink.soft))
        case .completed: Ink.symbol("checkmark.circle",center:icon,size:13,color:Ink.dim)
        case .interrupted: Ink.symbol("stop.circle",center:icon,size:13,color:Ink.dim)
        case .failed: Ink.symbol("exclamationmark.circle",center:icon,size:13,color:Ink.coral)
        }
    }
}

/// Locate a row without activating it or changing the desktop's read state.
final class RecentJump: TouchTarget {
    private let pending:Bool
    private(set) var count = 0
    init(pending:Bool) {
        self.pending=pending
        super.init(frame:.zero)
        isHidden = true
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func update(_ count: Int) {
        guard self.count != count else { return }
        self.count = count
        isHidden = count == 0
        if isHidden { cancelPress(); setHovered(false) }
        let text = pending ? tr("\(count) 个待处理会话，点按定位，不会打开会话或提交回复","\(count) pending. Locate without opening a thread or submitting a reply.")
            : tr("\(count) 个未读会话，点按定位\(count > 1 ? "下一条" : "")，不会标为已读","\(count) unread. Find the next thread without marking it as read.")
        identify(text,tip:text)
        needsDisplay = true
    }
    override func draw(_ rect:NSRect) {
        let value = count > 99 ? "99+" : String(count)
        let tint=pending ? Ink.waiting:Ink.unread
        let color = tint.withAlphaComponent(pressed ? 0.26 : (hot ? 0.20 : 0.12))
        Ink.box(bounds.insetBy(dx:2,dy:2),7,color)
        Ink.text((pending ? tr("待处理 ","Pending "):tr("未读 ","Unread "))+value,bounds,Ink.type(11.5,.medium,digits:true),tint,.center)
    }
}

/// Appears only when the mixed timeline has a running task out of sight.
/// Jump within the same list; never filter, reorder or open a conversation.
final class LiveJump: TouchTarget {
    let up: Bool
    private(set) var destination: Int?
    private var count = 0
    init(up:Bool) {
        self.up = up
        super.init(frame:.zero)
        isHidden = true
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func update(target:Int?, count:Int) {
        destination = target
        guard self.count != count else { return }
        self.count = count
        isHidden = target == nil
        if !isHidden {
            let direction = up ? tr("上","above") : tr("下","below")
            let tip = tr("\(direction)方有 \(count) 个会话运行中，点按定位到最近的一个","\(count) running \(direction). Show the nearest thread.")
            identify(tip,tip:tip)
        }
        needsDisplay = true
    }
    override func draw(_ rect:NSRect) {
        if hot || pressed { Ink.box(bounds.insetBy(dx:1,dy:1),6,pressed ? Ink.rule : Ink.hover) }
        let color = hot ? Ink.white : Ink.sky
        Ink.symbol(up ? "arrow.up" : "arrow.down",center:NSPoint(x:11,y:bounds.midY),size:10,color:color)
        Ink.text(count>99 ? "99+" : String(count),NSRect(x:19,y:0,width:27,height:bounds.height),
                 Ink.type(11.5,.medium,digits:true),color)
    }
}

/// Wheel events also reach us at the ends of the list, where the viewport
/// sometimes doesn't move at all. Preserve AppKit's normal scrolling.
final class SessionScrollView: NSScrollView {
    var onWheel: ((NSEvent) -> Void)?
    override func scrollWheel(with event:NSEvent) {
        onWheel?(event)
        super.scrollWheel(with:event)
    }
}

/// A single scroll surface. Only mount the visible rows and one neighbour at either end.
final class RecentView: FlippedView {
    let list = SessionScrollView()
    let above = LiveJump(up:true)
    let below = LiveJump(up:false)
    let unread = RecentJump(pending:false)
    let waiting = RecentJump(pending:true)
    private var pendingIndices = [Int]()
    private var lastPendingKey:String?
    private var runningIndices: [Int] = []
    private var unreadIndices: [Int] = []
    private var lastUnreadKey: String?
    let retry = Action(tr("暂时无法读取会话，点按重试","Threads unavailable. Click to retry."))
    private let sheet = FlippedView()
    private var entries: [Session] = []
    private(set) var rows: [Int:RecentRow] = [:]
    private(set) var shownRange = "" { didSet { if oldValue != shownRange { needsDisplay = true } } }
    private var clock = Date()
    private var blockScroll = false
    private weak var hovered: RecentRow?
    private var lastPointer: NSPoint?
    private var lastOrigin = NSPoint.zero
    private var wheelActive = false
    private var liveScroll = false
    private var scrolling: Bool { liveScroll || wheelActive }
    private var placeholder: String?
    var openThread: ((Session) -> Void)?
    var ignoreQuestion: ((QuestionChoice) -> Void)?
    var questionMenu: ((RecentRow,[QuestionChoice]) -> Void)?
    private let line = Placement.rowHeight

    override init(frame:NSRect) {
        super.init(frame:frame)
        list.drawsBackground = false
        list.borderType = .noBorder
        list.hasHorizontalScroller = false
        list.hasVerticalScroller = true
        list.scrollerStyle = .overlay
        list.scrollerKnobStyle = .light
        list.autohidesScrollers = true
        list.verticalScrollElasticity = .automatic
        list.documentView = sheet
        list.setAccessibilityLabel(tr("最近会话","Recent threads"))
        list.addTrackingArea(NSTrackingArea(rect:.zero,
            options:[.mouseMoved,.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil))
        list.onWheel = { [weak self] event in
            guard let self else { return }
            let phases = event.phase.union(event.momentumPhase)
            if phases == .mayBegin && event.scrollingDeltaY == 0 && event.scrollingDeltaX == 0 { return }
            self.wheelActive = !phases.intersection([.began,.changed,.stationary]).isEmpty
            self.lastPointer = event.locationInWindow
            self.cancelRowInteraction()
        }
        NotificationCenter.default.addObserver(self,selector:#selector(scrollStarted),
            name:NSScrollView.willStartLiveScrollNotification,object:list)
        NotificationCenter.default.addObserver(self,selector:#selector(scrollEnded),
            name:NSScrollView.didEndLiveScrollNotification,object:list)
        list.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self,selector:#selector(scrolled),
            name:NSView.boundsDidChangeNotification,object:list.contentView)
        addSubview(list)
        addSubview(retry)
        addSubview(waiting)
        addSubview(unread)
        unread.invoke = { [weak self] in self?.locate(pending:false) }
        waiting.invoke = { [weak self] in self?.locate(pending:true) }
        for jump in [above,below] {
            addSubview(jump)
            jump.invoke = { [weak self,weak jump] in
                guard let self, let jump, let target = jump.destination else { return }
                let edge = CGFloat(target) * self.line
                let y = jump.up ? edge : edge + self.line - self.list.contentSize.height
                self.list.contentView.scroll(to:NSPoint(x:0,y:max(0,y)))
                self.list.reflectScrolledClipView(self.list.contentView)
            }
        }
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    deinit { NotificationCenter.default.removeObserver(self) }

    private func locate(pending:Bool) {
        let indices=pending ? pendingIndices:unreadIndices
        guard !scrolling, let first=indices.first else {return}
        let offset = max(0,list.contentView.bounds.minY)
        let current = indices.first {entries[$0].key == (pending ? lastPendingKey:lastUnreadKey)}
        let target: Int
        if let current {
            target = indices.first { $0 > current } ?? first
        } else if pending {
            target = indices.first {CGFloat($0)*line>=offset-0.5} ?? first
        } else {
            target = indices.first { CGFloat($0)*line > offset+0.5 } ?? first
        }
        let limit = max(0,sheet.frame.height-list.contentSize.height)
        cancelRowInteraction()
        list.contentView.scroll(to:NSPoint(x:0,y:min(CGFloat(target)*line,limit)))
        list.reflectScrolledClipView(list.contentView)
        if pending {
            lastPendingKey=entries[target].key
        } else {
            lastPendingKey=nil
            lastUnreadKey=entries[target].key
        }
        for row in rows.values {row.located = row.entry.key==lastPendingKey}
    }

    private func highlight(_ row:RecentRow?) {
        guard hovered !== row else { return }
        hovered?.setHovered(false)
        hovered = row
        row?.setHovered(true)
    }
    private func cancelRowInteraction() {
        highlight(nil)
        rows.values.forEach { $0.cancelPress() }
    }
    @objc private func scrollStarted() {
        liveScroll = true
        cancelRowInteraction()
    }
    @objc private func scrollEnded() {
        liveScroll = false
        wheelActive = false
        cancelRowInteraction()
    }
    // Only a new pointer movement can re-enable hover. In particular, an
    // entered event, a data refresh or the end of momentum never selects a row.
    override func mouseMoved(with event:NSEvent) {
        pointerMoved(to:event.locationInWindow)
    }
    func pointerMoved(to point:NSPoint) {
        guard point != lastPointer else { return }
        lastPointer = point
        guard !scrolling, !isHidden, !list.isHidden else { return }
        let hit=list.hitTest(convert(point,from:nil))
        let row=hit as? RecentRow ?? hit?.superview as? RecentRow
        highlight(row)
        row?.ignoreButton.setHovered(hit === row?.ignoreButton)
    }
    override func mouseExited(with event:NSEvent) {
        lastPointer = nil
        highlight(nil)
    }

    func update(_ activity:Activity, now:Date) {
        blockScroll = true
        let oldOffset = max(0,list.contentView.bounds.minY)
        let index = Int(oldOffset/line)
        let anchor = oldOffset > 0 && index < entries.count ? entries[index].key : nil
        let newItems = activity.sessions
        let moved = !entries.elementsEqual(newItems,by: { $0.key == $1.key })
        if moved || !entries.elementsEqual(newItems,by:{ $0.executing == $1.executing }) {
            runningIndices = newItems.indices.filter { newItems[$0].executing }
        }
        if moved || !entries.elementsEqual(newItems,by:{ $0.needsUser == $1.needsUser }) {
            pendingIndices = newItems.indices.filter { newItems[$0].needsUser }
            waiting.update(pendingIndices.count)
            if !pendingIndices.contains(where:{newItems[$0].key==lastPendingKey}) {lastPendingKey=nil}
        }
        if moved || !entries.elementsEqual(newItems,by:{ $0.isUnread == $1.isUnread }) {
            unreadIndices = newItems.indices.filter { newItems[$0].isUnread }
            unread.update(unreadIndices.count)
            lastUnreadKey = nil
        }
        entries = newItems
        clock = now
        let top = Placement.headerHeight
        let area = NSRect(x:0,y:top,width:bounds.width,height:max(0,bounds.height-top))
        switch activity {
        case .loading: placeholder = tr("正在读取会话…","Loading threads…")
        case .ready: placeholder = entries.isEmpty ? tr("暂无会话","No threads") : nil
        case .unavailable: placeholder = nil
        }
        let failed = activity == .unavailable
        list.isHidden = entries.isEmpty
        retry.isHidden = !failed
        retry.frame = failed && area.width > 24 && area.height > 10 ? area.insetBy(dx:12,dy:5) : .zero
        let resized = list.frame != area
        if resized { list.frame = area }
        let docSize = NSSize(width:list.contentSize.width,height:line*CGFloat(entries.count))
        if sheet.frame.size != docSize { sheet.setFrameSize(docSize) }
        if moved || resized {
            var offset = oldOffset
            if let anchor, let updated = entries.firstIndex(where:{$0.key == anchor}) {
                offset = CGFloat(updated)*line + oldOffset.truncatingRemainder(dividingBy:line)
            }
            let limit = max(0,sheet.frame.height - list.contentView.bounds.height)
            list.contentView.scroll(to:NSPoint(x:0,y:min(limit,offset)))
            list.reflectScrolledClipView(list.contentView)
        }
        blockScroll = false
        scrolled()
        needsDisplay = true
    }
    @objc private func scrolled() {
        guard !blockScroll else { return }
        let viewport = list.contentView.bounds
        if lastOrigin != viewport.origin {
            lastOrigin = viewport.origin
            lastUnreadKey = nil
            lastPendingKey = nil
            cancelRowInteraction()
        }
        guard !entries.isEmpty else {
            cancelRowInteraction()
            liveScroll = false
            wheelActive = false
            lastPointer = nil
            shownRange = ""
            above.update(target:nil,count:0)
            below.update(target:nil,count:0)
            rows.values.forEach { $0.removeFromSuperview() }
            rows.removeAll()
            return
        }
        let first = min(entries.count-1,max(0,Int(floor(viewport.minY/line))))
        let end = min(entries.count,max(first+1,Int(ceil(viewport.maxY/line))))
        // A sliver of a clipped row is insufficient to identify the task.
        let upper = runningIndices.prefix { (CGFloat($0)+0.5)*line < viewport.minY }
        let lower = runningIndices.reversed().prefix { (CGFloat($0)+0.5)*line >= viewport.maxY }
        above.update(target:upper.last,count:upper.count)
        below.update(target:lower.last,count:lower.count)
        let leading:CGFloat=Language.isChinese ? 47:63
        waiting.frame=NSRect(x:leading,y:3,width:(waiting.count>9 ? 76:66)+(Language.isChinese ? 0:7),height:24)
        let badgeX:CGFloat=waiting.isHidden ? leading:waiting.frame.maxX+1
        unread.frame=NSRect(x:badgeX,y:3,width:(unread.count>9 ? 65:55)+(Language.isChinese ? 0:11),height:24)
        let firstJump:CGFloat=unread.isHidden ? badgeX:unread.frame.maxX+1
        above.frame = NSRect(x:firstJump,y:3,width:46,height:24)
        below.frame = NSRect(x:above.isHidden ? firstJump : above.frame.maxX,y:3,width:46,height:24)
        let visible = max(0,first-1)..<min(entries.count,end+1)
        // A click in progress must never be rebound to a different thread.
        for i in rows.keys.filter({ !visible.contains($0) || rows[$0]?.entry.key != entries[$0].key }) {
            guard let removed = rows.removeValue(forKey:i) else { continue }
            if hovered === removed { highlight(nil) }
            removed.cancelPress()
            removed.removeFromSuperview()
        }
        for i in visible {
            let item = entries[i]
            let row:RecentRow
            if let existing = rows[i] { row = existing }
            else {
                row = RecentRow(item)
                row.canPress = { [weak self] in self?.scrolling == false }
                row.invoke = { [weak self, weak row] in
                    guard let self, let row, self.rows[i] === row else { return }
                    self.openThread?(row.entry)
                }
                row.ignoreButton.invoke = { [weak self, weak row] in
                    guard let self,let row,self.rows[i] === row,!self.scrolling,!row.ignoreButton.isHidden else {return}
                    let choices=row.entry.questionChoices.filter{!$0.ignored}
                    if choices.count==1 {self.ignoreQuestion?(choices[0])}
                    else if !choices.isEmpty {self.questionMenu?(row,choices)}
                }
                rows[i] = row
                sheet.addSubview(row)
            }
            row.frame = NSRect(x:0,y:CGFloat(i)*line,width:sheet.bounds.width,height:line)
            row.located = item.key==lastPendingKey
            row.refresh(item,now:clock)
            if item.questionChoices.isEmpty {
                row.secondary=nil
            } else if row.secondary==nil {
                row.secondary = { [weak self,weak row] in
                    guard let self,let row,self.rows[i] === row,!self.scrolling else {return}
                    self.questionMenu?(row,row.entry.questionChoices)
                }
            }
            row.ignoreButton.secondary=row.secondary
        }
        shownRange = end-first == entries.count ? tr("\(entries.count) 条","\(entries.count)") : "\(first+1)–\(end) / \(entries.count)"
    }
    override func draw(_ dirtyRect:NSRect) {
        let top = Placement.headerHeight
        Ink.text(tr("最近","Recent"),NSRect(x:15,y:0,width:Language.isChinese ? 32:47,height:top),Ink.type(12.5,.medium),Ink.soft)
        let rangeStart = [below,above,unread,waiting].first(where:{!$0.isHidden})?.frame.maxX ?? (Language.isChinese ? 47:63)
        Ink.text(shownRange,NSRect(x:rangeStart,y:0,width:max(0,bounds.width-rangeStart-15),height:top),
                 Ink.type(11.5,.regular,digits:true),Ink.dim,.right)
        if let text = placeholder {
            Ink.text(text,NSRect(x:16,y:top,width:bounds.width-32,height:bounds.height-top),Ink.type(12),Ink.dim,.center)
        }
    }
}
