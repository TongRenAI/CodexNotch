import AppKit

struct ReminderPresentation {
    var snapshot:QuotaSnapshot?
    var cardAlerts = false
    var newsAlerts = false
    var newsChecked:Date?
    var newsSource:String?
    var latest:ResetPost?
    var receipts=NewsReceipts()
    func visiblePost(at now:Date)->ResetPost? {
        guard newsAlerts,let latest,latest.relevant(at:now) else {return nil}
        return latest
    }
    func newsLight(at now:Date)->MessageLight.Kind? {
        guard let post=visiblePost(at:now) else {return nil}
        return receipts.hasRead(post) ? .seenPost:.newPost
    }
    var fetching = false
    var effect = CompletionEffect.fireworks
    var library = EffectLibrary()
    var indicators = true
    var autoPlay = true
    var playing = false
    var reduced = false

    static let stamp:DateFormatter = {
        let f = DateFormatter()
        f.locale = Language.locale
        f.timeZone = CardPlan.zone
        f.dateFormat = Language.datePattern
        return f
    }()
    func inventory(at now:Date) -> [ResetCard]? {
        guard let sample = snapshot,(0...1800).contains(now.timeIntervalSince(sample.checked)) else { return nil }
        return sample.cards?.filter { ($0.expires ?? .distantFuture)>now }
    }
    func attention(at now:Date) -> QuotaCue? {
        if let days = inventory(at:now)?.first?.daysLeft(at:now),days<=7 {
            return days<=3 ? .threeDays : .sevenDays
        }
        return visiblePost(at:now) == nil ? nil:.news
    }
}

final class NotchToggle:TouchTarget {
    private(set) var on = false
    private let label:String
    init(_ label:String, tip:String) {
        self.label = label
        super.init(frame:.zero)
        identify(label,tip:tip)
        setAccessibilityRole(.checkBox)
        refresh(false)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func refresh(_ value:Bool) {
        on = value
        setAccessibilityValue(NSNumber(value:value))
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        let track = NSRect(x:bounds.midX-15,y:bounds.midY-9,width:30,height:18)
        Ink.box(track,9,on ? (hot ? Ink.mint : NSColor(rgb:0x36B996)) :
                    (hot ? NSColor(rgb:0x585C65) : NSColor(rgb:0x363941)))
        let x = on ? track.maxX-16 : track.minX+2
        Ink.box(NSRect(x:x,y:track.minY+2,width:14,height:14),7,pressed ? Ink.soft : Ink.white)
    }
}

final class AlertRow:TouchTarget {
    private let symbol:String
    private var title = ""
    private var detail = ""
    private var color = Ink.sky
    init(_ symbol:String) {
        self.symbol = symbol
        super.init(frame:.zero)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func update(title:String, detail:String, color:NSColor, tip:String) {
        self.title = title
        self.detail = detail
        self.color = color
        identify(title+Language.separator+detail,tip:tip)
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        if hot || pressed { Ink.box(bounds.insetBy(dx:0,dy:2),9,Ink.hover) }
        let x:CGFloat = 5
        Ink.box(NSRect(x:x,y:bounds.midY-15,width:30,height:30),9,color.withAlphaComponent(0.13))
        Ink.symbol(symbol,center:NSPoint(x:x+15,y:bounds.midY),size:15,color:color)
        let width = bounds.width-61
        Ink.text(title,NSRect(x:45,y:6,width:width,height:20),Ink.type(13,.semibold),Ink.white)
        Ink.text(detail,NSRect(x:45,y:26,width:width,height:18),Ink.type(11.5,.regular,digits:true),Ink.soft)
        Ink.symbol("chevron.right",center:NSPoint(x:bounds.maxX-9,y:bounds.midY),size:9,color:hot ? Ink.white : Ink.dim)
    }
}

final class EffectChoice:TouchTarget {
    let style:CompletionEffect
    weak var shelf:EffectShelf?
    private(set) var chosen = false
    private var thumbnail:NSImage?
    init(_ style:CompletionEffect, art:URL?) {
        self.style = style
        if style != .random, let file = art?.appendingPathComponent(style.rawValue+".png") {
            thumbnail = NSImage(contentsOf:file)
        }
        super.init(frame:.zero)
        identify(style.name)
        setAccessibilityHelp(style.description+tr("。左右滑动浏览，右键管理特效。",". Scroll to browse. Right-click to manage effects."))
        setAccessibilityRole(.radioButton)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    override func scrollWheel(with event:NSEvent) { shelf?.scrollWheel(with:event) }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {secondary?();return}
        shelf?.down(event.locationInWindow.x)
        super.mouseDown(with:event)
    }
    override func mouseDragged(with event:NSEvent) { shelf?.dragged(event.locationInWindow.x) }
    override func mouseUp(with event:NSEvent) {
        if shelf?.up(event.locationInWindow.x)==true {cancelPress();return}
        super.mouseUp(with:event)
    }
    override func keyDown(with event:NSEvent) {
        if shelf?.handleKey(event) != true {super.keyDown(with:event)}
    }
    func select(_ value:Bool) {
        chosen = value
        setAccessibilityValue(NSNumber(value:value))
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        let f = bounds.insetBy(dx:1,dy:1)
        let boundary = NSBezierPath(roundedRect:f,xRadius:11,yRadius:11)
        NSGraphicsContext.saveGraphicsState()
        boundary.addClip()
        Ink.box(f,0,NSColor(rgb:0x101622))
        thumbnail?.draw(in:NSRect(x:1,y:1,width:f.width,height:f.height-10),from:.zero,
                        operation:.sourceOver,fraction:chosen || hot ? 1:0.82,respectFlipped:true,hints:nil)
        NSGradient(starting:NSColor.black.withAlphaComponent(0),ending:NSColor(rgb:0x101114,alpha:0.97))?
            .draw(in:NSRect(x:0,y:bounds.height-42,width:bounds.width,height:42),angle:90)
        Ink.text(style.name,NSRect(x:0,y:bounds.height-25,width:bounds.width,height:21),
                 Ink.type(11.5,.medium),chosen || hot ? Ink.white : NSColor(rgb:0xD1D4DA),.center)
        if chosen {
            let c = NSPoint(x:f.maxX-13,y:14)
            Ink.box(NSRect(x:c.x-7,y:c.y-7,width:14,height:14),7,Ink.mint)
            Ink.symbol("checkmark",center:c,size:9,color:.black)
        }
        NSGraphicsContext.restoreGraphicsState()
        (chosen ? Ink.mint : NSColor.white.withAlphaComponent(hot ? 0.42:0.13)).setStroke()
        boundary.lineWidth = chosen ? 1.4 : 0.75
        boundary.stroke()
    }
}

final class ReminderView:FlippedView {
    let cards = AlertRow("ticket")
    let news = AlertRow("antenna.radiowaves.left.and.right")
    let cardToggle = NotchToggle(tr("重置卡到期提醒","Reset credit reminders"),tip:tr("在重置卡到期前 7 天和 3 天各提醒一次，不自动兑换","Remind me 7 and 3 days before expiry. Credits are never redeemed automatically."))
    let newsToggle = NotchToggle(tr("公开重置预告通知","Public reset alerts"),tip:tr("只提醒未来的重置和线索，到点自动撤下。仅读取 Codex Reset 和 Codex Radar，不上传额度或会话信息。","Upcoming resets and hints only. Alerts expire at the stated time. Reads Codex Reset and Codex Radar without sending usage or chat data."))
    let autoToggle = NotchToggle(tr("回复完成后自动播放","Autoplay after a reply"),tip:tr("本机和 SSH 共用，20 秒内合并播放","Local and SSH completions within 20 seconds share one effect."))
    let preview = Action(tr("预览","Preview"),symbol:"play.fill",hint:tr("预览所选特效（8 秒）","Preview this effect for 8 seconds"))
    let shelf:EffectShelf
    let shuffle = ShuffleButton(frame:.zero)
    let progress = ShelfPosition(frame:.zero)
    var effects:[EffectChoice] {shelf.choices}
    private var model = ReminderPresentation()
    init(art:URL?) {
        shelf = EffectShelf(art:art)
        super.init(frame:.zero)
        [cards,news,cardToggle,newsToggle,autoToggle,preview,shuffle,shelf,progress].forEach { addSubview($0) }
        progress.shelf=shelf
        shelf.onScroll = { [weak self] offset,visible in self?.progress.update(offset,visible:visible) }
        setAccessibilityLabel(tr("额度提醒与回复特效","Usage alerts and completion effects"))
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    func update(_ model:ReminderPresentation, now:Date, reveal:Bool = false) {
        self.model = model
        let w = bounds.width
        cards.frame = NSRect(x:0,y:3,width:w-51,height:50)
        news.frame = NSRect(x:0,y:57,width:w-51,height:50)
        cardToggle.frame = NSRect(x:w-40,y:12,width:40,height:32)
        newsToggle.frame = NSRect(x:w-40,y:66,width:40,height:32)
        autoToggle.frame = NSRect(x:w-97,y:119,width:40,height:32)
        preview.frame = NSRect(x:w-39,y:120,width:37,height:30)
        cardToggle.refresh(model.cardAlerts)
        newsToggle.refresh(model.newsAlerts)
        autoToggle.refresh(model.autoPlay)
        let label = model.playing ? tr("停止播放","Stop playback") : (model.reduced ? tr("系统已开启减少动态效果","Reduce Motion is on") : tr("预览","Preview ")+model.effect.name+tr("（8 秒）"," (8s)"))
        preview.symbol = model.playing ? "stop.fill" : "play.fill"
        preview.identify(label,tip:label)
        let navY=bounds.height-35
        shuffle.frame = NSRect(x:67,y:120,width:75,height:30)
        shuffle.show(model.effect == .random)
        shelf.frame=NSRect(x:5,y:156,width:w-10,height:max(40,navY-161))
        progress.frame=NSRect(x:0,y:navY,width:w,height:30)
        shelf.configure(model.library,choice:model.effect,reveal:reveal)
        let available = model.inventory(at:now)
        var detail = tr("等待账户更新","Waiting for account data")
        var shade = Ink.amber
        if let items = available {
            if let first = items.first {
                if let expiry = first.expires, let days = first.daysLeft(at:now) {
                    let hours = Int(ceil(expiry.timeIntervalSince(now)/3600))
                    let left = hours <= 24 ? tr("还剩 \(hours) 小时","\(hours)h left") : tr("还剩 \(days) 天","\(days)d left")
                    detail = (items.count > 1 ? tr("最近 ","Next · ") : "")+ReminderPresentation.stamp.string(from:expiry)+tr(" 到期 · "," · ")+left
                    if days <= 3 { shade = Ink.coral }
                } else { detail = tr("未提供到期时间","Expiry date unavailable") }
            } else { detail = tr("暂无可用重置卡","No credits available") }
        } else if model.snapshot != nil { detail = tr("数据暂不可用，请刷新","No recent data. Refresh to retry.") }
        let title = tr("重置卡","Reset credits") + (available.map { tr("  ·  \($0.count) 张","  ·  \($0.count)") } ?? "")
        cards.update(title:title,detail:detail,color:shade,tip:tr("查看所有重置卡和提醒时间（当地时间）","View all credits and reminder times in local time"))
        let latest = model.visiblePost(at:now)
        let fetched = model.newsChecked.map { Readout.clockFormat.string(from:$0) }
        let status:String
        if !model.newsAlerts { status = tr("未开启监测 · 查看公开来源","Off · View sources") }
        else if let latest, let timing = latest.timing(ReminderPresentation.stamp) {
            status = latest.kind == .hint
                ? timing+tr(" · 未确认 · 查看原文"," · Unconfirmed · View post")
                : tr("预计 ","Expected ")+timing+tr(" · 查看原文"," · View post")
        }
        else if let fetched { status = fetched+tr(" 已检查 · 暂无后续重置预告"," · No upcoming reset") }
        else { status = model.fetching ? tr("正在查询公开动态…","Checking public posts…") : tr("来源暂不可用，请稍后刷新","Source unavailable. Try again later.") }
        let flag=latest.map{model.receipts.hasRead($0) ? tr("已读","Read"):tr("未读","Unread")}
        let heading=(latest?.kind.label ?? tr("重置预告","Reset news"))+(flag.map{"  ·  "+$0} ?? "")
        let note = latest?.kind == .hint ? tr("原帖提到了未来的操作，是否重置尚未确认。请以个人用量为准。\n",
                                              "The wording suggests a possible reset. Check your usage to confirm.\n") : ""
        news.update(title:heading,detail:status,color:Ink.sky,
                    tip:latest.map { note+$0.quote+"\n"+(model.newsSource ?? "") } ?? model.newsSource ?? tr("查看 Tibo、Codex Radar 和 Codex Reset","View Tibo, Codex Radar and Codex Reset"))
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        Ink.box(NSRect(x:5,y:111,width:bounds.width-10,height:0.5),0,Ink.rule)
        Ink.text(tr("完成特效","Effects"),NSRect(x:5,y:121,width:59,height:28),Ink.type(13,.semibold),Ink.white)
        Ink.text(tr("自动播放","Autoplay"),NSRect(x:bounds.width-167,y:121,width:64,height:28),Ink.type(11.5),Ink.soft,.right)
        Ink.box(NSRect(x:bounds.width-49,y:128,width:0.5,height:14),0,Ink.rule)
        Ink.box(preview.frame.insetBy(dx:0,dy:2),8,Ink.sky.withAlphaComponent(0.13))
    }
}
