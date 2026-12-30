import AppKit

/// Generates previews from real AppKit views and fictitious session names. Never captures the screen.
final class Wallpaper: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        let colors = [NSColor(rgb:0x6E91A9),NSColor(rgb:0x637896),NSColor(rgb:0x535C79)]
        NSGradient(colors:colors)?.draw(in:bounds,angle:25)
        Ink.box(NSRect(x:0,y:0,width:bounds.width,height:32),0,NSColor.white.withAlphaComponent(0.16))
    }
}

// cacheDisplay omits the running Core Animation mask. Draw the same Wing
// at a fixed phase for a reproducible still, then restore the actual control.
final class SampleActivity: FlippedView {
    weak var source:Wing?
    var mode:ActivityDisplay = .running
    override func draw(_ dirtyRect:NSRect) {
        source?.drawStatic(tint:mode.orange ? Wing.waitingColors.light:Wing.activityColors.light,
                           angle:mode.spinning ? .pi/3:nil)
    }
}

/// Use native Wing views and example data to distinguish the color of the
/// ring from the small event dot, even when their colors differ.
final class QuotaKey:FlippedView {
    static let entries:[(Int,QuotaCue?,String,String)] = [
        (68,nil,"绿色","剩余超过 25%"),
        (21,nil,"黄色","剩余 11% 至 25%"),
        (8,nil,"红色","剩余 10% 及以下"),
        (68,.cardAdded,"绿点","新增重置卡"),
        (68,.sevenDays,"黄点","7 天内到期"),
        (68,.threeDays,"红点","3 天内到期"),
        (68,.news,"蓝点","公开重置消息")
    ]
    static func position(_ i:Int)->NSPoint {
        i<3 ? NSPoint(x:19+CGFloat(i)*186,y:63) : NSPoint(x:19+CGFloat(i-3)*140,y:171)
    }
    override func draw(_ rect:NSRect) {
        Ink.box(bounds,0,NSColor(rgb:0x0B0F17))
        Ink.text("左侧大环",NSRect(x:23,y:15,width:110,height:28),Ink.type(17,.semibold),Ink.white)
        Ink.text("显示本周剩余额度，任务运行时保持静止",NSRect(x:117,y:16,width:445,height:28),Ink.type(12,.regular),Ink.soft)
        Ink.box(NSRect(x:22,y:119,width:552,height:1),0,Ink.rule)
        Ink.text("环旁小点",NSRect(x:23,y:132,width:110,height:28),Ink.type(17,.semibold),Ink.white)
        Ink.text("收到新提示时轻闪三次，点左侧查看详情",NSRect(x:117,y:133,width:445,height:28),Ink.type(12,.regular),Ink.soft)
        for (i,item) in Self.entries.enumerated() {
            let p=Self.position(i)
            let color=item.1?.tint ?? Ink.quota(Gallery.fixture([],item.0))
            Ink.text(item.2,NSRect(x:p.x+53,y:p.y-1,width:80,height:19),Ink.type(13,.semibold),color)
            Ink.text(item.3,NSRect(x:p.x+53,y:p.y+16,width:121,height:20),Ink.type(11,.regular),Ink.white)
        }
        Ink.text("示例数据    ·    额度数据过旧时大环也会变黄。蓝点表示公开消息，个人额度以实际读数为准。",
                 NSRect(x:23,y:226,width:559,height:21),Ink.type(10.5,.regular),Ink.soft)
    }
    static func save(_ base:URL) throws {
        let rect=NSRect(x:0,y:0,width:596,height:263)
        let window=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let view=QuotaKey(frame:rect)
        window.contentView=view
        for (i,item) in entries.enumerated() {
            let wing=Wing(.quota)
            wing.frame=NSRect(origin:position(i),size:NSSize(width:48,height:35))
            wing.attention=item.1
            wing.refresh(Gallery.fixture([],item.0))
            if let cue=item.1 {
                if cue == .news {precondition(wing.toolTip?.contains("未读")==true)} else {precondition(wing.toolTip == cue.caption)}
            }
            view.addSubview(wing)
        }
        view.layoutSubtreeIfNeeded()
        guard let rep=view.bitmapImageRepForCachingDisplay(in:rect) else {fatalError("image")}
        view.cacheDisplay(in:rect,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:base.appendingPathComponent("quota-signals.png"))
        window.close()
    }
}

@main
struct Gallery {
    static func snapshot(_ island:IslandView,_ state:Readout,_ ground:Wallpaper) -> Data {
        let bounds=ground.bounds
        guard let rep=ground.bitmapImageRepForCachingDisplay(in:bounds) else {fatalError("image")}
        let active = !state.activity.running.isEmpty
        let phase=SampleActivity(frame:island.right.frame)
        if active {
            island.right.isHidden=true
            phase.source=island.right
            phase.mode=state.activity.display
            island.addSubview(phase)
        }
        defer {
            phase.removeFromSuperview()
            island.right.isHidden=false
        }
        ground.cacheDisplay(in:bounds,to:rep)
        return rep.representation(using:.png,properties:[:])!
    }
    static func checkFrames(_ view:NSView) {
        let box = view.frame
        precondition(!box.isNull && box.minX.isFinite && box.minY.isFinite &&
                     box.width.isFinite && box.height.isFinite, "non-finite view frame")
        view.subviews.forEach { checkFrames($0) }
    }
    static let p = Placement.make(screen:NSRect(x:0,y:0,width:1512,height:982),
                    visible:NSRect(x:0,y:0,width:1512,height:950),
                    left:NSRect(x:0,y:950,width:665,height:32),
                    right:NSRect(x:850,y:950,width:662,height:32),safe:32)
    static let now = Date(timeIntervalSince1970:1797229380)
    /// Dispatch events to this private, off-screen window only. Never post system events.
    static func click(_ target: TouchTarget, in window: NSWindow) {
        let loc = target.convert(NSPoint(x: target.bounds.midX,y: target.bounds.midY),to:nil)
        guard let hit = window.contentView?.hitTest(loc), hit === target else {
            print("Hit test missed",type(of: target),loc,window.contentView?.hitTest(loc) as Any)
            exit(2)
        }
        for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let touch = NSEvent.mouseEvent(with:kind,location:loc,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                         windowNumber:window.windowNumber,context:nil,eventNumber:1,
                                         clickCount:1,pressure:1)!
            // macOS discards NSWindow.sendEvent for invisible windows. Exercise the actual
            // hit-tested view. The live --verify path separately checks window dispatch.
            if kind == .leftMouseDown { hit.mouseDown(with: touch) }
            else { hit.mouseUp(with: touch) }
        }
    }

    static func sample(_ i:Int, _ status:Session.Status) -> Session {
        let names = ["为阅读器添加键盘快捷键","选择夜间模式的配色","优化相册的加载速度",
                     "为日期选择器补充测试","绘制星空主题图标","优化相册的加载速度"]
        let actions = ["已运行命令","正在搜索网页","正在修改文件","已读取文件","正在处理","已修改文件"]
        let title = i < names.count ? names[i] : "会话示例 \(i+1)"
        let id = String(format:"00000000-0000-4000-8000-%012x",i+1)
        let start = now.addingTimeInterval(-273-Double(i)*83)
        return Session(id:id,name:title,project:i<3 ? "Studio" : "demo",
                       started:start,updated:now.addingTimeInterval(-Double(i)*80),
                       action:SessionAction(label:actions[i%actions.count]),status:status,readMarker:.read)
    }
    static func fixture(_ entries:[Session], _ remaining:Int=74, problem:QuotaError?=nil) -> Readout {
        let weekly = Weekly(remaining:remaining,resets:Date(timeIntervalSince1970:1797720996),checked:now)
        return Readout(activity:.ready(entries),weekly:weekly,problem:problem,now:now)
    }

    static func checkInteractions(_ v:IslandView, in window:NSWindow, state:Readout) {
        let feed = v.recent, scroll = feed.list
        var log: [String] = []
        v.left.invoke = { log.append("L") }
        v.right.invoke = { log.append("R") }
        v.fold.invoke = { log.append("fold") }
        v.visibilityButton.invoke = { log.append("visibility") }
        v.refresh.invoke = { log.append("refresh") }
        v.clear.invoke = { log.append("avoid") }
        v.quit.invoke = { log.append("quit") }
        v.openThread = { log.append($0.id) }
        for target in [v.left,v.right,v.fold,v.visibilityButton,v.refresh,v.clear,v.quit] as [TouchTarget] {
            click(target,in:window)
        }
        precondition(log == ["L","R","fold","visibility","refresh","avoid","quit"])
        let entries = state.activity.sessions
        precondition(entries.count==136 && state.activity.counter=="11")
        precondition(scroll.contentSize.height==Placement.rowHeight*10 && feed.shownRange=="1–10 / 136")
        precondition(feed.rows.count<=12 && feed.rows[0]!.showingProgress)
        let first = feed.rows[0]!
        click(first,in:window)
        precondition(log.last==entries[0].id && first.toolTip!.contains("Studio"))
        let right = first.convert(NSPoint(x:first.bounds.width-24,y:first.bounds.midY),to:nil)
        precondition(window.contentView?.hitTest(right) === first,"animated mark does not steal clicks")
        var fresh = entries
        fresh[0].action = SessionAction(label:"等待确认",warning:true)
        v.render(fixture(fresh),at:p,expanded:true)
        precondition(feed.rows[0] === first && first.detail.contains("等待确认"),"in-place action")
        fresh[0].status = .completed
        v.render(fixture(fresh),at:p,expanded:true)
        precondition(feed.rows[0] === first && !first.showingProgress && first.accessibilityLabel()!.contains("已完成"))
        fresh[0].status = .running
        v.render(fixture(fresh),at:p,expanded:true)
        precondition(feed.rows[0] === first && first.showingProgress && first.accessibilityLabel()!.contains("运行中"))
        func move(_ y:CGFloat) {
            scroll.contentView.scroll(to:NSPoint(x:0,y:y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        precondition(feed.above.isHidden && !feed.below.isHidden && feed.below.destination==10)
        let beforeJump = log.count
        click(feed.below,in:window)
        precondition(log.count==beforeJump && feed.below.isHidden && feed.above.destination==0)
        precondition(feed.shownRange=="2–11 / 136","jump locates eleventh without opening it")
        click(feed.above,in:window)
        precondition(feed.shownRange=="1–10 / 136","jump back to the first")
        move(Placement.rowHeight)
        precondition(feed.shownRange=="2–11 / 136","eleventh live session is available")
        click(feed.rows[10]!,in:window)
        precondition(log.last==entries[10].id,"eleventh row opens the correct thread")
        click(feed.rows[5]!,in:window)
        precondition(log.last==entries[5].id && entries[5].title==entries[2].title)
        click(feed.rows[2]!,in:window)
        precondition(log.last==entries[2].id && log.last != entries[5].id)
        let bottom = scroll.documentView!.frame.height - scroll.contentView.bounds.height
        move(bottom)
        precondition(feed.shownRange=="127–136 / 136" && feed.rows.count<=12)
        click(feed.rows[135]!,in:window)
        precondition(log.last==entries.last!.id,"oldest link")
        let oldRow = feed.rows[135]!
        fresh.insert(sample(300,.completed),at:0)
        v.render(fixture(fresh),at:p,expanded:true)
        precondition(feed.shownRange=="128–137 / 137","preserve first visible ID when inserted")
        let n = log.count
        oldRow.invoke?()
        precondition(log.count==n,"detached rows cannot route to the wrong target")
        click(feed.rows[136]!,in:window)
        precondition(log.last==entries.last!.id,"oldest after insert")
        move(13*Placement.rowHeight+7)
        let y = scroll.contentView.bounds.minY
        let anchor = feed.rows[13]!.entry.id
        fresh.removeFirst()
        v.render(fixture(fresh),at:p,expanded:true)
        precondition(scroll.contentView.bounds.minY==y-Placement.rowHeight && feed.rows[12]!.entry.id==anchor,"fractional scroll anchor")
        v.render(state,at:p,expanded:false)
        precondition(feed.isHidden && feed.rows.isEmpty && feed.shownRange.isEmpty && v.visibilityButton.isHidden)
        v.render(state,at:p,expanded:true)
        precondition(!feed.isHidden && feed.shownRange=="1–10 / 136","opens to latest")
        v.render(fixture([entries[1],entries[7]]),at:p,expanded:true)
        precondition(feed.rows.count==2 && scroll.contentView.bounds.minY==0)
        click(feed.rows[1]!,in:window)
        precondition(log.last==entries[7].id)
        v.render(fixture([]),at:p,expanded:true)
        precondition(feed.rows.isEmpty && feed.list.isHidden && feed.retry.isHidden)
        precondition(feed.above.isHidden && feed.below.isHidden)
        var failure = fixture([])
        failure.activity = .unavailable
        v.render(failure,at:p,expanded:true)
        feed.retry.invoke = { log.append("retry") }
        click(feed.retry,in:window)
        precondition(log.last=="retry")
        v.render(state,at:p,expanded:true)
        precondition(feed.retry.isHidden && feed.retry.frame == .zero)
        let scattered = (0..<131).map { sample($0, [14,73,129].contains($0) ? .running : .completed) }
        v.render(fixture(scattered),at:p,expanded:true)
        precondition(feed.below.destination==14 && feed.above.isHidden)
        click(feed.below,in:window)
        precondition(feed.shownRange=="6–15 / 131" && feed.below.destination==73)
        click(feed.below,in:window)
        precondition(feed.shownRange=="65–74 / 131" && feed.above.destination==14 && feed.below.destination==129)
        click(feed.below,in:window)
        precondition(feed.shownRange=="121–130 / 131" && feed.above.destination==73 && feed.below.isHidden)
        click(feed.above,in:window)
        precondition(feed.shownRange=="74–83 / 131" && feed.above.destination==14 && feed.below.destination==129)
        click(feed.rows[73]!,in:window)
        precondition(log.last==scattered[73].id)
        checkFrames(v)
        print("PASS scattered running tasks above and below in the mixed list")
        print("PASS controls, one 10-row list, 11th live and 136th overall, anchored refresh, icon changes, safe clicks, retry")
    }

    static func checkPointer(_ v:IslandView, in window:NSWindow, state:Readout) {
        let feed = v.recent
        var opened = [String]()
        v.openThread = { opened.append($0.key) }
        func move(_ y:CGFloat) {
            feed.list.contentView.scroll(to:NSPoint(x:0,y:y))
            feed.list.reflectScrolledClipView(feed.list.contentView)
        }
        func hovered() -> [Int] { feed.rows.filter { $0.value.hot }.keys.sorted() }
        func event(_ type:NSEvent.EventType,_ point:NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        func enter(_ target:RecentRow,_ point:NSPoint) {
            target.mouseEntered(with:NSEvent.enterExitEvent(with:.mouseEntered,location:point,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:1,trackingNumber:0,userData:nil)!)
        }
        let row = feed.rows[1]!
        precondition(row.entry.hostID != nil && row.toolTip!.contains("SSH") && row.toolTip!.contains("example"))
        click(row,in:window)
        precondition(opened == [row.entry.key])
        opened.removeAll()
        let line = Placement.rowHeight
        move(16*line+30)
        let first = feed.rows[21]!
        let point = first.convert(NSPoint(x:100,y:12),to:nil)
        feed.pointerMoved(to:point)
        precondition(hovered()==[21])
        move(17*line+30)
        let next = feed.rows[22]!
        precondition(feed.shownRange=="18–28 / 131" && window.contentView?.hitTest(point) === next)
        enter(first,point)
        enter(next,point)
        feed.pointerMoved(to:point)
        v.render(state,at:p,expanded:true)
        precondition(hovered().isEmpty && opened.isEmpty,"no highlight on tracking events, stale position or timer refresh")
        let shifted = NSPoint(x:point.x+4,y:point.y)
        feed.pointerMoved(to:shifted)
        precondition(hovered()==[22],"real movement enables only one hover")
        let top = feed.rows[19]!.convert(NSPoint(x:140,y:14),to:nil)
        feed.pointerMoved(to:top)
        precondition(hovered()==[19],"no accumulated hover")
        NotificationCenter.default.post(name:NSScrollView.willStartLiveScrollNotification,object:feed.list)
        feed.pointerMoved(to:point)
        next.mouseDown(with:event(.leftMouseDown,point))
        next.mouseUp(with:event(.leftMouseUp,point))
        precondition(hovered().isEmpty && opened.isEmpty,"no press during live scroll")
        NotificationCenter.default.post(name:NSScrollView.didEndLiveScrollNotification,object:feed.list)
        feed.pointerMoved(to:point)
        precondition(hovered().isEmpty,"ending scroll never restores stale hover")
        feed.pointerMoved(to:shifted)
        precondition(hovered()==[22])
        next.mouseDown(with:event(.leftMouseDown,point))
        precondition(next.pressed)
        move(17*line+34)
        next.mouseUp(with:event(.leftMouseUp,point))
        precondition(!next.pressed && hovered().isEmpty && opened.isEmpty,"a four-point scroll cancels a pending click")
        next.mouseDown(with:event(.leftMouseDown,point))
        next.mouseUp(with:event(.leftMouseUp,point))
        precondition(opened==[next.entry.key],"intentional click after a scroll still works")
        // Propagate pixel wheel phases only to the view's callback, never to the system.
        func wheel(_ phase:Int64,_ momentum:Int64,_ delta:Int32) {
            let cg = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:delta,wheel2:0,wheel3:0)!
            cg.setIntegerValueField(.scrollWheelEventScrollPhase,value:phase)
            cg.setIntegerValueField(.scrollWheelEventMomentumPhase,value:momentum)
            feed.list.onWheel?(NSEvent(cgEvent:cg)!)
        }
        wheel(1,0,-6)
        feed.pointerMoved(to:top)
        precondition(hovered().isEmpty,"swipe begins")
        wheel(2,0,-12)
        feed.pointerMoved(to:shifted)
        precondition(hovered().isEmpty,"swipe continues")
        wheel(4,0,0)
        wheel(0,1,-8)
        feed.pointerMoved(to:point)
        precondition(hovered().isEmpty,"momentum begins")
        wheel(0,2,-4)
        feed.pointerMoved(to:top)
        precondition(hovered().isEmpty,"momentum continues")
        wheel(0,3,0)
        precondition(hovered().isEmpty,"momentum ends without pointer movement")
        feed.pointerMoved(to:shifted)
        precondition(hovered()==[22] && opened.count==1,"hover after momentum")
        feed.pointerMoved(to:top)
        v.render(state,at:p,expanded:false)
        v.render(state,at:p,expanded:true)
        precondition(hovered().isEmpty && feed.shownRange=="1–10 / 131")
        print("PASS remote click and tooltip, 18–28 viewport, late enter events, scroll cancellation, one hover after pointer motion")
    }

    static func checkUnread(_ v:IslandView, in window:NSWindow, state:Readout) {
        var items = state.activity.sessions
        let feed = v.recent
        var opened = [String]()
        v.openThread = { opened.append($0.key) }
        precondition(state.activity.counter == "0" && Ink.activity(state.activity) == Ink.unread)
        precondition(Ink.activity(state.activity.compact) == Ink.unread)
        precondition(feed.unread.count == 2 && !feed.unread.isHidden && v.right.messageKind == .unread)
        precondition(v.right.accessibilityLabel()?.contains("2 个未读") == true)
        precondition(feed.rows[0]!.toolTip!.contains("未读") && feed.rows[1]!.toolTip!.contains("未读"))
        precondition(feed.rows[2]!.toolTip!.contains("已读"))
        let first = feed.rows[0]!
        precondition(first.entry.status == .completed && first.entry.isUnread)
        precondition(feed.rows[1]?.entry.status == .indexedSSH && feed.rows[1]?.entry.isUnread == true)
        items[1].readMarker = .read
        items[19].readMarker = .unread
        items[74].readMarker = .unread
        items[8].status = .running
        items[120].status = .running
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.rows[0] === first && feed.rows[1]?.entry.isUnread == false)
        precondition(feed.unread.count == 3 && Ink.activity(fixture(items).activity) == Ink.sky && v.right.messageKind == .unread)
        click(feed.unread,in:window)
        precondition(feed.shownRange=="20–29 / 131" && feed.rows[19]?.entry.isUnread == true)
        precondition(feed.above.destination==8 && feed.below.destination==120)
        precondition(feed.unread.frame.maxX <= feed.above.frame.minX && feed.above.frame.maxX <= feed.below.frame.minX)
        v.render(fixture(items),at:p,expanded:true)
        click(feed.unread,in:window)
        precondition(feed.shownRange=="75–84 / 131")
        click(feed.unread,in:window)
        precondition(feed.shownRange=="1–10 / 131" && opened.isEmpty)
        click(feed.rows[0]!,in:window)
        precondition(opened == [items[0].key] && feed.rows[0]!.entry.isUnread)
        // The sidebar alone clears a marker. No jump, hover or local click can clear it early.
        for i in items.indices { items[i].readMarker = .read; items[i].status = .completed }
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.unread.isHidden && Ink.activity(fixture(items).activity) == Ink.dim && v.right.messageKind == nil)
        precondition(v.right.accessibilityLabel()?.contains("没有未读") == true)
        precondition(feed.rows[0]!.toolTip!.contains("已读") && !feed.rows[0]!.entry.isUnread)
        for i in items.indices { items[i].readMarker = .unread }
        items[0].status = .running
        items[1].status = .running
        items[1].hostID = "remote-ssh-discovered:lab"
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.unread.count == 131 && feed.rows[1]!.showingProgress && feed.rows[1]!.entry.isUnread)
        v.render(fixture(items),at:p,expanded:false)
        precondition(feed.unread.isHidden && feed.rows.isEmpty)
        print("PASS read / unread, folded color, SSH, accessibility, locate and wrap, no implicit read")
    }

    static func checkWaiting(_ v:IslandView, in window:NSWindow, state:Readout) {
        var items=state.activity.sessions
        let feed=v.recent
        var opened=[String]()
        v.openThread={opened.append($0.key)}
        precondition(state.activity.counter=="4" && state.activity.display == .mixed)
        precondition(Ink.activity(state.activity.compact)==Ink.waiting && feed.waiting.count==3 && v.right.messageKind == .unread)
        precondition(feed.unread.count==2 && !feed.unread.isHidden && !feed.waiting.isHidden)
        precondition(feed.waiting.frame.maxX <= feed.unread.frame.minX)
        precondition(feed.waiting.toolTip!.contains("3 个待处理"))
        precondition(feed.rows[0]!.detail=="等待输入  ·  00:26" && !feed.rows[0]!.showingProgress)
        precondition(feed.rows[5]!.detail.contains("等待审批") && !feed.rows[5]!.showingProgress)
        precondition(feed.rows[2]!.showingProgress && feed.rows[5]!.entry.isUnread)
        precondition(feed.below.isHidden && feed.above.isHidden)
        for i in [0,5,14,0] {
            click(feed.waiting,in:window)
            precondition(feed.rows[i]?.located==true && feed.rows.values.filter(\.located).count==1)
            precondition(feed.shownRange=="\(i+1)–\(i+10) / 131")
            v.render(fixture(items),at:p,expanded:true)
            precondition(feed.rows[i]?.located==true && opened.isEmpty)
        }
        click(feed.waiting,in:window)
        click(feed.rows[5]!,in:window)
        precondition(opened==[items[5].key] && feed.rows[5]!.entry.isUnread)
        items[5].pending=[]
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.waiting.count==2 && feed.rows[5]!.showingProgress && !feed.rows[5]!.located)
        items[0].pending=[]
        items[14].pending=[]
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.waiting.isHidden && feed.unread.frame.minX==47 && feed.unread.count==2)
        for i in items.indices {
            items[i].readMarker = .unread
            items[i].status = .running
            if i>0 && i<130 {items[i].pending=[WaitRequest(kind:.input,id:"x")]}
        }
        v.render(fixture(items),at:p,expanded:true)
        precondition(feed.waiting.count==129 && feed.unread.count==131)
        precondition(feed.above.destination==0 && feed.below.destination==130)
        precondition(feed.waiting.frame.maxX<=feed.unread.frame.minX && feed.unread.frame.maxX<=feed.above.frame.minX)
        precondition(feed.above.frame.maxX<=feed.below.frame.minX && feed.below.frame.maxX<feed.bounds.width-70)
        v.render(fixture(items),at:p,expanded:false)
        precondition(feed.waiting.isHidden && feed.rows.isEmpty)
        print("PASS input and approval, 3 waiting, click to locate/wrap, row target, 99+ header, read markers intact")
    }

    static func checkQuestion(_ v:IslandView,in window:NSWindow,state:Readout) {
        let feed=v.recent
        let row=feed.rows[0]!,button=row.ignoreButton
        var chosen=[QuestionChoice](),options=[QuestionChoice](),opened=[String]()
        feed.ignoreQuestion={chosen.append($0)}
        feed.questionMenu={_,items in options=items}
        v.openThread={opened.append($0.key)}
        precondition(!button.isHidden && row.showingProgress && row.detail.contains("02:19"))
        precondition(button.accessibilityLabel()=="忽略本次提问" && button.toolTip?.contains("不会回答")==true)
        precondition(button.frame.minX>21+Ink.width(row.detail,Ink.type(11,.regular,digits:true)) &&
                     button.frame.maxX<row.bounds.width-32 && button.frame.maxY<=row.bounds.height)
        precondition(feed.rows[1]!.ignoreButton.isHidden && feed.waiting.count==1)
        let point=button.convert(NSPoint(x:button.bounds.midX,y:button.bounds.midY),to:nil)
        func mouse(_ type:NSEvent.EventType,_ count:Int=1)->NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:count,pressure:1)!
        }
        button.rightMouseDown(with:mouse(.rightMouseDown))
        precondition(options==row.entry.questionChoices && chosen.isEmpty && opened.isEmpty)
        options=[]
        feed.pointerMoved(to:point)
        precondition(button.hot && row.hot && feed.rows.values.filter(\.hot).count==1)
        button.mouseDown(with:mouse(.leftMouseDown))
        NotificationCenter.default.post(name:NSScrollView.willStartLiveScrollNotification,object:feed.list)
        button.mouseUp(with:mouse(.leftMouseUp))
        click(button,in:window)
        NotificationCenter.default.post(name:NSScrollView.didEndLiveScrollNotification,object:feed.list)
        precondition(!button.hot && !row.hot && !button.pressed && chosen.isEmpty && opened.isEmpty)
        var rows=state.activity.sessions
        let additional=WaitRequest(kind:.input,id:"turn/other",since:now,nonblocking:true)
        button.mouseDown(with:mouse(.leftMouseDown))
        rows[0].pending=[additional]
        v.render(fixture(rows),at:p,expanded:true)
        button.mouseUp(with:mouse(.leftMouseUp))
        precondition(chosen.isEmpty,"a replacement during a click invalidates the old target")
        rows[0].pending+=state.activity.sessions[0].pending
        v.render(fixture(rows),at:p,expanded:true)
        click(button,in:window)
        precondition(options.count==2 && options[0].request==additional && chosen.isEmpty && opened.isEmpty)
        options=[]
        v.render(state,at:p,expanded:true)
        click(button,in:window)
        precondition(chosen==row.entry.questionChoices && chosen.count==1 && opened.isEmpty)
        var reminders=QuestionReminders()
        var muted=state
        precondition(reminders.perform(chosen[0],on:&muted.activity))
        v.render(muted,at:p,expanded:true)
        precondition(feed.waiting.isHidden && button.isHidden && row.showingProgress &&
                     !row.detail.contains("待回执") && row.toolTip?.contains("右键可恢复")==true)
        row.mouseDown(with:mouse(.leftMouseDown,2))
        row.mouseUp(with:mouse(.leftMouseUp,2))
        precondition(opened.isEmpty,"a double click cannot fall through to the row")
        row.rightMouseDown(with:mouse(.rightMouseDown))
        precondition(options.count==1 && options[0].ignored && opened.isEmpty)
        precondition(reminders.perform(options[0],on:&muted.activity))
        v.render(muted,at:p,expanded:true)
        precondition(!button.isHidden && feed.waiting.count==1 && row.showingProgress)
        click(row,in:window)
        precondition(opened==[row.entry.key] && chosen.count==1)
        for kind in [WaitRequest.Kind.input,.approval] {
            rows[0].pending=[WaitRequest(kind:kind,id:"blocking",since:now)]
            v.render(fixture(rows),at:p,expanded:true)
            precondition(button.isHidden && row.secondary==nil && !row.showingProgress)
        }
        v.render(fixture([]),at:p,expanded:true)
        button.invoke?()
        precondition(chosen.count==1 && opened.count==1)
        print("PASS ignore/undo one async question, menu selection, scroll and rebind cancellation, blocking safeguards")
    }

    static func reminderPages(_ base:URL) throws {
        var state = fixture([sample(0,.running),sample(1,.completed)],68)
        state.now = Date(timeIntervalSince1970:1798005600)
        let now = state.now
        let week = Weekly(remaining:68,resets:now.addingTimeInterval(5*86400+6000),checked:now)
        state.weekly = week
        let size = p.frame(page:.reminders,rows:0).size
        let rect = NSRect(x:0,y:0,width:521,height:size.height+32)
        let window = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let ground = Wallpaper(frame:rect)
        window.contentView = ground
        let v = IslandView(frame:NSRect(x:(rect.width-size.width)/2,y:0,width:size.width,height:size.height))
        ground.addSubview(v)
        var page = NotchPage.folded
        func open(_ target:NotchPage) {
            page = page.toggling(target)
            v.render(state,at:p,page:page)
            v.frame.origin.x = (rect.width-v.frame.width)/2
            ground.layoutSubtreeIfNeeded()
        }
        func save(_ name:String) throws {
            try snapshot(v,state,ground).write(to:base.appendingPathComponent(name+".png"))
        }
        let card = ResetCard(key:"sample",expires:now.addingTimeInterval(2*86400+27500))
        v.preferences.snapshot = QuotaSnapshot(scope:"fixture",checked:now,weekly:week,cards:[card],shared:false)
        v.left.invoke = { open(.reminders) }
        v.right.invoke = { open(.sessions) }
        v.render(state,at:p,page:.folded)
        v.frame.origin.x = (rect.width-v.frame.width)/2
        click(v.left,in:window)
        precondition(page == .reminders && !v.reminders.isHidden  && v.recent.isHidden)
        precondition(v.left.attention == .threeDays && v.reminders.cards.accessibilityLabel()!.contains("剩 3 天"))
        precondition(!v.reminders.newsToggle.on && !v.reminders.cardToggle.on)
        try save("reminders")
        var clicks = 0
        for control in [v.reminders.cards,v.reminders.news,v.reminders.cardToggle,v.reminders.newsToggle,
                        v.reminders.autoToggle,v.reminders.preview,v.motion,v.visibilityButton] as [TouchTarget] {
            control.invoke = { clicks += 1 }
            click(control,in:window)
        }
        precondition(clicks == 8)
        let shelf = v.reminders.shelf
        precondition(v.reminders.effects.count==11 && shelf.maximum>0 && shelf.offset==0)
        precondition(v.motion.on && !v.motion.isHidden && v.motion.frame.maxX<v.visibilityButton.frame.minX)
        let buttonFrame = v.visibilityButton.frame
        precondition(!v.visibilityButton.isHidden && buttonFrame.maxX<v.refresh.frame.minX)
        precondition(buttonFrame.midY==v.refresh.frame.midY && v.visibilityButton.accessibilityRole() == .menuButton)
        precondition(v.motion.frame.midY==v.refresh.frame.midY)
        v.motion.invoke = {
            v.preferences.indicators.toggle()
            v.render(state,at:p,page:page)
        }
        click(v.motion,in:window)
        precondition(!v.motion.on && v.preferences.autoPlay)
        click(v.motion,in:window)
        precondition(v.motion.on && v.preferences.autoPlay)
        func near(_ x:CGFloat) {precondition(abs(shelf.offset-x)<0.6,"offset \(shelf.offset) expected \(x)")}
        func scroll(_ x:CGFloat) {shelf.wheel(x:-x,y:0,precise:true,phase:.changed,momentum:[])}
        for _ in 0..<32 {scroll(0.125)}
        near(4)
        scroll(8)
        shelf.wheel(x:0,y:0,precise:true,phase:.ended,momentum:[])
        near(12)
        v.render(state,at:p,page:page)
        near(12)
        shelf.wheel(x:-21,y:0,precise:true,phase:[],momentum:.changed)
        near(33)
        shelf.wheel(x:0,y:-1,precise:false,phase:[],momentum:[])
        shelf.wheel(x:0,y:-1,precise:false,phase:[],momentum:[])
        near(77)
        shelf.down(40);shelf.dragged(61)
        precondition(shelf.up(61) && v.preferences.effect == .fireworks)
        near(56)
        shelf.wheel(x:-61,y:0,precise:true,phase:[],momentum:.changed)
        near(56)
        shelf.down(520);shelf.dragged(86)
        precondition(shelf.up(86))
        near(490)
        let held=shelf.offset
        v.preferences.reduced=true
        v.render(state,at:p,page:page)
        near(held)
        scroll(13);near(held+13)
        v.preferences.reduced=false
        let bar=v.reminders.progress
        shelf.seek(0)
        click(bar,in:window)
        near(shelf.maximum/2)
        precondition(abs(bar.fraction-0.5)<0.005)
        scroll(8500);near(shelf.maximum)
        scroll(-9900);near(0)
        let target=v.reminders.effects[0]
        var accidental=0
        target.invoke={ accidental += 1 }
        let startPoint=target.convert(NSPoint(x:75,y:20),to:nil)
        for (index,kind) in [NSEvent.EventType.leftMouseDown,.leftMouseDragged,.leftMouseUp].enumerated() {
            let point=NSPoint(x:startPoint.x-(index==0 ? 0:21),y:startPoint.y)
            let e=NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:Double(index),
                windowNumber:window.windowNumber,context:nil,eventNumber:index,clickCount:1,pressure:1)!
            if index==0 {target.mouseDown(with:e)}
            else if index==1 {target.mouseDragged(with:e)}
            else {target.mouseUp(with:e)}
        }
        precondition(accidental==0)
        near(21)
        shelf.seek(0)
        precondition(Set(v.reminders.effects.map{$0.frame.minY}).count==1)
        precondition(v.reminders.effects.allSatisfy { $0.toolTip == nil })
        for (i,c) in v.reminders.effects.enumerated() {
            shelf.revealCard(c)
            precondition(shelf.contentView.bounds.insetBy(dx:-1,dy:-1).contains(c.frame))
            precondition(c.frame.height>54 && c.frame.width>104)
            precondition(!v.reminders.effects.prefix(i).contains(where:{$0.frame.intersects(c.frame)}))
            c.invoke = { v.preferences.effect = c.style; v.render(state,at:p,page:page) }
            click(c,in:window)
            precondition(c.chosen && v.reminders.effects.filter(\.chosen).count==1)
            if c.style == .thunder {try save("shelf-swords")}
        }
        precondition(v.preferences.effect == .rainbow)
        near(shelf.maximum)
        precondition(abs(shelf.visibleChoices.last!.frame.maxX-shelf.contentView.bounds.maxX)<1)
        try save("shelf-nature")
        v.reminders.shuffle.invoke = { v.preferences.effect = .random; v.render(state,at:p,page:page) }
        click(v.reminders.shuffle,in:window)
        precondition(v.reminders.shuffle.on && v.preferences.effect == .random)
        near(shelf.maximum)
        shelf.nudge(-48)
        near(shelf.maximum-48)
        precondition(v.preferences.effect == .random && v.reminders.effects.allSatisfy{!$0.chosen})
        try save("reminders-random")
        shelf.revealCard(v.reminders.effects[3])
        click(v.reminders.effects[3],in:window)
        precondition(!v.reminders.shuffle.on && v.preferences.effect == .blossom)
        try save("shelf-flowers")
        v.preferences.library.hide(.thunder)
        v.preferences.library.hide(.sword)
        v.preferences.library.hide(.convergence)
        v.render(state,at:p,page:page)
        precondition(shelf.offset<=shelf.maximum && shelf.visibleChoices.count==8)
        v.preferences.library.hide(.landscape)
        v.preferences.library.hide(.rainbow)
        v.render(state,at:p,page:page)
        precondition(shelf.offset<=shelf.maximum && shelf.visibleChoices.count==6)
        v.preferences.library = EffectLibrary()
        v.preferences.cardAlerts = true
        v.preferences.newsAlerts = true
        v.preferences.newsChecked = now
        v.preferences.effect = .aurora
        v.render(state,at:p,page:page)
        try save("reminders-enabled")
        let number=(UInt64(now.timeIntervalSince1970*1000)-1288834974657)<<22
        let post=ResetPost(id:String(number),link:"https://x.com/thsottiaux/status/\(number)",date:now,text:"Reset lands tomorrow.")!
        v.preferences.latest=post
        var fixtureRows=state.activity.sessions
        fixtureRows[1].readMarker = .unread
        let before=state.activity
        state.activity = .ready(fixtureRows)
        v.render(state,at:p,page:page)
        precondition(v.left.attention == .threeDays && v.left.messageKind == .newPost && v.left.lightPosition.y==24)
        precondition(v.right.messageKind == .unread && v.right.lightPosition.y==8)
        precondition(v.left.lightPosition.x + v.right.lightPosition.x == p.side)
        precondition(v.left.toolTip!.contains("3 天") && v.left.toolTip!.contains("未读"))
        precondition(v.reminders.news.accessibilityLabel()!.contains("未读"))
        try save("lights-alerts")
        v.preferences.receipts.markRead(post,now:now)
        v.render(state,at:p,page:page)
        precondition(v.left.attention == .threeDays && v.left.messageKind == .seenPost)
        precondition(v.reminders.news.accessibilityLabel()!.contains("已读") && v.left.toolTip!.contains("已读"))
        try save("lights-seen")
        v.preferences.snapshot=nil
        v.render(state,at:p,page:page)
        precondition(v.left.lightPosition.y==8 && v.left.messageKind == .seenPost && v.left.attention == .news)
        var later=state
        later.now=now.addingTimeInterval(37*3600)
        v.render(later,at:p,page:page)
        precondition(v.left.messageKind==nil && v.right.messageKind == .unread)
        later.readStateAvailable=false
        v.render(later,at:p,page:page)
        precondition(v.right.messageKind==nil)
        v.preferences.latest=nil
        state.activity=before
        print("PASS mirror positions · read and unread news · simultaneous card · invalid or expired state")
        v.preferences.snapshot = nil
        v.preferences.autoPlay = false
        v.render(state,at:p,page:page)
        precondition(v.reminders.cards.accessibilityLabel()!.contains("等待") && v.left.attention == nil)
        click(v.right,in:window)
        precondition(page == .sessions && v.motion.isHidden && v.reminders.isHidden && v.recent.rows.count==2)
        precondition(!v.visibilityButton.isHidden && v.visibilityButton.frame == buttonFrame)
        click(v.left,in:window)
        precondition(page == .reminders && v.recent.rows.isEmpty)
        click(v.left,in:window)
        precondition(page == .folded && v.motion.isHidden && v.reminders.isHidden && v.visibilityButton.isHidden)
        click(v.right,in:window)
        click(v.right,in:window)
        precondition(page == .folded)
        checkFrames(v)
        window.close()
        print("PASS independent left/right, hide menu in both headers, collapse, 8 targets, 11 scenes, swipes, dragging, hide/restore, shuffle, toggles and unavailable cards")
    }

    /// Public timestamp and synthetic quota. No live feed or real notifications.
    static func hintPanel(_ base:URL) throws {
        let posted=ISO8601DateFormatter().date(from:"2026-12-28T00:04:56Z")!
        let now=posted.addingTimeInterval(7200)
        let past=ResetPost(id:"2137338978378641753",link:"https://x.com/thsottiaux/status/2137338978378641753",
                           date:posted,text:"At 4pm PST today, something was pressed. It takes 10-15 minutes for the world to notice.")!
        let number=(UInt64(posted.timeIntervalSince1970*1000)-1288834974657)<<22
        let post=ResetPost(id:String(number),link:"https://x.com/thsottiaux/status/\(number)",
                           date:posted,text:"At 4pm PST tomorrow, something will be pressed. It takes 10-15 minutes for the world to notice.")!
        var state=fixture([],68)
        state.now=now
        state.weekly=Weekly(remaining:68,resets:now.addingTimeInterval(3*86400),checked:now)
        let size=p.frame(page:.reminders,rows:0).size
        let rect=NSRect(x:0,y:0,width:521,height:size.height+32)
        let window=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        defer { window.close() }
        let ground=Wallpaper(frame:rect)
        window.contentView=ground
        let view=IslandView(frame:NSRect(x:(rect.width-size.width)/2,y:0,width:size.width,height:size.height))
        ground.addSubview(view)
        view.preferences.snapshot=QuotaSnapshot(scope:"fixture",checked:now,weekly:state.weekly,cards:[],shared:false)
        view.preferences.effect = .random
        view.preferences.newsAlerts = true
        view.preferences.cardAlerts = true
        view.preferences.newsChecked=now
        view.preferences.latest=past
        view.preferences.newsSource=ResetSource.feed.name
        view.render(state,at:p,page:.reminders)
        ground.layoutSubtreeIfNeeded()
        let row=view.reminders.news
        precondition(view.left.messageKind == nil && !view.left.possibleReset && view.left.attention == nil)
        precondition(row.accessibilityLabel()!.contains(tr("暂无后续重置预告","No upcoming reset")) && !row.toolTip!.contains(past.quote))
        try snapshot(view,state,ground).write(to:base.appendingPathComponent("reset-expired.png"))
        view.preferences.latest=post
        view.render(state,at:p,page:.reminders)
        precondition(view.left.messageKind == .newPost && view.left.possibleReset && view.left.attention == .news)
        precondition(view.left.toolTip!.contains(tr("可能重置","Possible reset")))
        precondition(row.accessibilityLabel()!.contains(tr("未确认","Unconfirmed")) && row.toolTip!.contains(post.quote))
        precondition(row.accessibilityLabel()!.contains(ReminderPresentation.stamp.string(from:post.target!)))
        try snapshot(view,state,ground).write(to:base.appendingPathComponent("reset-hint.png"))
        view.preferences.receipts.markRead(post,now:now)
        view.render(state,at:p,page:.reminders)
        precondition(view.left.messageKind == .seenPost && view.left.toolTip!.contains(tr("已读","hint read")))
        var boundary=state
        boundary.now=post.target!
        view.render(boundary,at:p,page:.folded)
        precondition(view.left.messageKind == nil && !view.left.possibleReset && view.left.attention == nil)
        view.render(boundary,at:p,page:.reminders)
        precondition(row.accessibilityLabel()!.contains(tr("暂无后续重置预告","No upcoming reset")) && !row.toolTip!.contains(post.quote))
        view.preferences.newsAlerts=false
        view.render(state,at:p,page:.reminders)
        precondition(view.left.messageKind == nil && !view.left.possibleReset && !row.toolTip!.contains(post.quote))
        print("PASS no past hint, future hint timing, tooltip, read state, exact expiration and opt-out")
    }

    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let base = URL(fileURLWithPath:CommandLine.arguments[1])
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        try hintPanel(base)
        if CommandLine.arguments.contains("--hint-only") { return }
        try QuotaKey.save(base)
        try reminderPages(base)
        let mixed:[Session.Status] = [.running,.interrupted,.completed,.completed,.completed,.failed]
        let current = (0..<131).map { sample($0,$0<mixed.count ? mixed[$0] : .completed) }
        let history = (0..<131).map { sample($0,$0==1 ? .interrupted : .completed) }
        let eleven = (0..<136).map { sample($0,$0<11 ? .running : .completed) }
        let active = (0..<123).map { sample($0,.running) }
        var ssh = current
        ssh[1] = Session(id:current[1].id,name:"整理新手入门指南",project:"Gallery",
                         started:nil,updated:now,status:.indexedSSH,hostID:"remote-ssh-discovered:example")
        ssh[2] = sample(2,.interrupted)
        ssh[3] = Session(id:current[3].id,name:"运行预览测试",project:"demo",
                         started:now.addingTimeInterval(-98),updated:now,action:SessionAction(label:"远端运行中"),
                         status:.running,hostID:"remote-ssh-discovered:example")
        var unread = history
        unread[0].readMarker = .unread
        unread[1] = ssh[1]
        unread[1].readMarker = .unread
        var allRead = unread
        allRead[0].readMarker = .read
        allRead[1].readMarker = .read
        var activeUnread = unread
        activeUnread[1] = Session(id:unread[1].id,name:unread[1].name,project:"Gallery",started:now.addingTimeInterval(-98),updated:now,status:.running,hostID:unread[1].hostID,readMarker:.unread)
        activeUnread[1].action = SessionAction(label:"远端运行中")
        activeUnread[4] = Session(id:current[4].id,name:"这是一条较长的未读会话标题，可以检查圆点与图标之间是否有足够的距离",project:"demo",started:nil,updated:now,status:.completed)
        activeUnread[4].readMarker = .unread
        activeUnread[19].status = .running
        var pending=history
        for i in [0,2,5,14] {pending[i].status = .running}
        pending[0].pending=[WaitRequest(kind:.input,id:"ask1",since:now.addingTimeInterval(-26))]
        pending[5].pending=[WaitRequest(kind:.approval,id:"approve",since:now.addingTimeInterval(-72))]
        pending[14].pending=[WaitRequest(kind:.input,id:"ask2",since:now.addingTimeInterval(-301))]
        pending[5].readMarker = .unread
        pending[1].readMarker = .unread
        var waiting=pending
        waiting[2].status = .completed
        var questions=[sample(0,.running),sample(1,.running),sample(2,.completed)]
        questions[0].pending=[WaitRequest(kind:.input,id:"turn/question",since:now.addingTimeInterval(-139),nonblocking:true)]
        var ignored=fixture(questions,24)
        var example=QuestionReminders()
        precondition(example.perform(questions[0].questionChoices[0],on:&ignored.activity))
        var varied = current
        varied[2].status = .running
        varied[3].status = .failed
        varied[4] = Session(id:current[4].id,name:"测试很长的标题在展开列表中会不会遮挡右侧的会话状态图标",
                            project:"demo",started:nil,updated:now,status:.completed)
        var error = fixture([])
        error.activity = .unavailable
        let missing = Readout(activity:.unavailable,weekly:nil,problem:.noWeeklyWindow,now:now)
        var loading = fixture([])
        loading.waitingForList = true
        let cases:[(String,Readout,Bool)] = [
            ("ignore-question",fixture(questions,24),true),("ignored-question",ignored,true),
            ("lights-both",fixture(activeUnread),false),("lights-idle",fixture(unread),false),
            ("lights-pending",fixture(waiting),false),("lights-mixed",fixture(pending),false),
            ("waiting-mixed",fixture(pending),true),("waiting-all",fixture(waiting),true),
            ("waiting-only",fixture([pending[0]]),false),("waiting-compact",fixture(pending),false),
            ("unread-compact",fixture(unread),false),("read-compact",fixture(allRead),false),
            ("unread",fixture(unread),true),("all-read",fixture(allRead),true),("unread-running",fixture(activeUnread),true),
            ("compact",fixture(Array(active.prefix(3)),75),false),("expanded",fixture(current),true),("ssh",fixture(ssh),true),
            ("single",fixture([active[0]],75),false),("single-detail",fixture([active[0]]),true),
            ("idle",fixture(history),true),("many",fixture(varied),true),("large",fixture(active,0),false),
            ("double-digits",fixture(Array(active.prefix(99)),100),false),("recent",fixture(history),true),
            ("recent-with-live",fixture(current),true),("eleven-with-recent",fixture(eleven),true),
            ("recent-empty",fixture([]),true),("recent-error",error,true),("unknown",missing,true),
            ("stale",fixture(current,75,problem:.timeout),true),("loading",loading,true)
        ]
        for (name,state,expanded) in cases {
            let size = p.frame(expanded:expanded,rows:state.rowCount).size
            let rect = NSRect(x:0,y:0,width:521,height:size.height + (expanded ? 32 : 25))
            let window = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            let ground = Wallpaper(frame:rect)
            window.contentView = ground
            let island = IslandView(frame:NSRect(x:(rect.width-size.width)/2,y:0,width:size.width,height:size.height))
            ground.addSubview(island)
            if name.hasPrefix("lights-") {
                let number=(UInt64(state.now.timeIntervalSince1970*1000)-1288834974657)<<22
                let post=ResetPost(id:String(number),link:"https://x.com/thsottiaux/status/\(number)",date:state.now,text:"Reset lands tomorrow.")!
                island.preferences.newsAlerts=true
                island.preferences.latest=post
                if name=="lights-idle" || name=="lights-pending" {island.preferences.receipts.markRead(post,now:state.now)}
            }
            island.render(state,at:p,expanded:expanded)
            ground.layoutSubtreeIfNeeded()
            checkFrames(island)
            if state.activity == .unavailable {
                precondition(!island.recent.retry.isHidden && island.recent.retry.frame.height > 0)
            } else { precondition(island.recent.retry.frame == .zero) }
            try snapshot(island,state,ground).write(to:base.appendingPathComponent(name+".png"))
            let pad = (size.width - p.width) / 2
            precondition(island.left.frame.maxX == pad + p.side && island.right.frame.minX == pad + p.side + 185)
            precondition(island.right.frame.maxX == pad + p.width)
            if expanded {
                precondition(island.recent.rows.count<=12)
                for (index,row) in island.recent.rows {
                    let item = state.activity.sessions[index]
                    precondition(row.entry.id==item.id && row.showingProgress==item.executing)
                    precondition(row.accessibilityLabel()?.contains(item.waitingLabel ?? item.status.label)==true)
                    precondition(row.toolTip?.contains(item.project)==true)
                }
            }
            if name=="waiting-mixed" { checkWaiting(island,in:window,state:state) }
            if name=="ignore-question" { checkQuestion(island,in:window,state:state) }
            if name=="ssh" { checkPointer(island,in:window,state:state) }
            if name=="unread" { checkUnread(island,in:window,state:state) }
            if name=="eleven-with-recent" { checkInteractions(island,in:window,state:state) }
            print(name,window.convertToBacking(rect).size)
            window.close()
        }
    }
}
