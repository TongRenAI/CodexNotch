import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A deterministic, offline gallery. No windows on screen and no access to
/// SessionStore, the Codex client, the notification center or user projects.
private final class Background:FlippedView {
    override func draw(_ rect:NSRect) {
        NSGradient(colors:[NSColor(rgb:0x24576A),NSColor(rgb:0x24334F),NSColor(rgb:0x383259)])?.draw(in:bounds,angle:19)
        Ink.box(NSRect(x:0,y:0,width:bounds.width,height:32),0,NSColor.white.withAlphaComponent(0.10))
    }
}
private final class Still:FlippedView {
    weak var wing:Wing?
    var mode:ActivityDisplay = .running
    var phase:Double=0
    override func draw(_ rect:NSRect) {
        let colors = mode.orange ? Wing.waitingColors:Wing.activityColors
        let distance=0.5-0.5*cos(phase*2*Double.pi)
        let tint=colors.light.blended(withFraction:distance,of:colors.deep)!
        wing?.drawStatic(tint:tint,angle:mode.spinning ? .pi/3+phase*4*Double.pi:nil)
    }
}

/// Render the same Wing paths used by the app, with example values only.
private final class Legend:FlippedView {
    let now:Date
    let examples:[Session]
    init(with sample:Readout) {
        now=sample.now
        examples=sample.activity.sessions
        super.init(frame:NSRect(x:0,y:0,width:868,height:540))
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }
    override func draw(_ rect:NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else { return }
        Ink.box(bounds,0,NSColor(rgb:0x12151B))
        let box=NSRect(x:0,y:0,width:44,height:32)
        for x:CGFloat in [12,440] {
            Ink.box(NSRect(x:x,y:12,width:416,height:516),14,NSColor(rgb:0x06080B))
            let title=x<100 ? tr("左侧   周额度与提醒","Left   Usage and alerts"):tr("右侧   任务与未读","Right   Threads and unread replies")
            Ink.text(title,NSRect(x:x+20,y:20,width:382,height:32),Ink.type(16,.semibold),Ink.white)
            Ink.box(NSRect(x:x+20,y:59,width:376,height:1),0,Ink.rule)
        }
        func cell(_ index:Int,_ wing:Wing,_ text:String,mode:ActivityDisplay = .idle) {
            let x:CGFloat=wing.kind == .quota ? 12:440
            let y=64+CGFloat(index)*51
            let font=Ink.type(14,.medium)
            precondition(Ink.width(text,font)<316,"Legend label too wide")
            Ink.text(text,NSRect(x:x+84,y:y,width:316,height:51),font,NSColor(rgb:0xDADEE6))
            c.saveGState()
            c.translateBy(x:x+44-1.5*(wing.kind == .quota ? 25.5:18.5),y:y+1.5)
            c.scaleBy(x:1.5,y:1.5)
            if mode != .idle {
                let blue=Wing.activityColors.light.blended(withFraction:0.4,of:Wing.activityColors.deep)!
                let orange=Wing.waitingColors.light.blended(withFraction:0.34,of:Wing.waitingColors.deep)!
                wing.drawStatic(tint:mode.orange ? orange:blue,angle:mode.spinning ? 0.4:nil,arcTint:blue)
            } else {wing.drawStatic()}
            c.restoreGState()
        }
        func quota(_ i:Int,_ remaining:Int?,_ text:String,age:TimeInterval=0,
                   card:QuotaCue?=nil,post:MessageLight.Kind?=nil) {
            let wing=Wing(.quota)
            wing.frame=box
            wing.attention=card
            wing.newsLight=post
            let q=remaining.map {Weekly(remaining:$0,resets:nil,checked:now.addingTimeInterval(-age))}
            wing.refresh(Readout(weekly:q,now:now))
            cell(i,wing,text)
        }
        quota(0,76,tr("本周剩余 26% 至 100%","26% to 100% left this week"))
        quota(1,18,tr("本周剩余 11% 至 25%","11% to 25% left"))
        quota(2,8,tr("本周剩余 0% 至 10%","0% to 10% left"))
        quota(3,76,tr("上次读数已超过 7 分钟","Last reading over 7 minutes old"),age:480)
        quota(4,nil,tr("等待有效读数","Waiting for a valid reading"))
        quota(5,76,tr("新增重置卡，短暂显示绿点","New reset credit · brief green dot"),card:.cardAdded)
        quota(6,76,tr("重置卡将在 4 至 7 天内到期","Credit expires in 4 to 7 days"),card:.sevenDays)
        quota(7,76,tr("3 天内到期，还有未读重置预告","Due within 3 days · unread forecast"),card:.threeDays,post:.newPost)
        quota(8,76,tr("重置预告已读，预计时间还没到","Upcoming reset · forecast read"),post:.seenPost)
        func tasks(_ i:Int,_ state:Activity,_ text:String,animated:Bool=false) {
            let wing=Wing(.activity)
            wing.frame=box
            wing.refresh(Readout(activity:state,now:now))
            cell(i,wing,text,mode:animated ? state.display:.idle)
        }
        let work=examples[0],prompt=examples[1],unread=examples[2]
        precondition(work.executing && prompt.needsUser && !prompt.executing && unread.isUnread)
        tasks(0,.ready([work]),tr("正在运行","Running"),animated:true)
        tasks(1,.ready([prompt]),tr("全部在等输入或审批","All waiting for input or approval"),animated:true)
        tasks(2,.ready([work,prompt]),tr("有待处理项，仍在运行","Pending request while work continues"),animated:true)
        tasks(3,.ready([work,unread]),tr("正在运行，另有未读","Running with an unread reply"),animated:true)
        tasks(4,.ready([unread]),tr("空闲，有未读","Idle with an unread reply"))
        tasks(5,.ready([]),tr("空闲，未检测到未读","Idle with no known unread replies"))
        tasks(6,.loading,tr("正在读取会话","Loading threads"))
        tasks(7,.unavailable,tr("暂时无法读取会话","Thread status unavailable"))
        tasks(8,.ready([work]),tr("关闭动效后仍在运行","Running with indicator motion off"))
    }
}

@main private enum Screenshots {
    static let now=Calendar(identifier:.gregorian).date(from:DateComponents(year:2027,month:5,day:11,hour:10,minute:24))!
    static let placement=Placement.make(screen:NSRect(x:0,y:0,width:1512,height:982),
        visible:NSRect(x:0,y:0,width:1512,height:950),left:NSRect(x:0,y:950,width:666,height:32),
        right:NSRect(x:846,y:950,width:666,height:32),safe:32)

    static func readout()->Readout {
        let titles=[tr("为阅读器添加键盘快捷键","Add keyboard shortcuts to the reader"),
                    tr("选择夜间模式的配色","Choose colors for dark mode"),
                    tr("优化相册的加载速度","Speed up the photo gallery"),
                    tr("为日期选择器补充测试","Test the date picker"),
                    tr("绘制星空主题图标","Draw a constellation icon"),
                    tr("整理新手入门指南","Edit the getting started guide")]
        var list=titles.enumerated().map { index,title in
            Session(id:String(format:"00000000-0000-4000-8000-%012x",index+1),name:title,project:"Studio",
                    started:now.addingTimeInterval(-124-Double(index)*45),updated:now.addingTimeInterval(-60*Double(index)),
                    status:index<2 ? .running:.completed,readMarker:index==2 ? .unread:.read)
        }
        list[0].action=SessionAction.labelFor(kind:"fileChange",status:"inProgress",detail:"",completionAge:nil)
        list[1].pending=[WaitRequest(kind:.input,id:"sample",since:now.addingTimeInterval(-18))]
        list[3].hostID="remote-ssh-discovered:example"
        let week=Weekly(remaining:76,resets:now.addingTimeInterval(4*86400+3600),checked:now)
        return Readout(activity:.ready(list),weekly:week,now:now)
    }
    static func check(_ view:NSView) {
        if view.isHidden {return}
        if !Language.isChinese {
            let texts=[view.accessibilityLabel(),view.accessibilityHelp(),view.toolTip]
            for case let text? in texts {
                precondition(!text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || $0=="，" || $0=="。" },"Unlocalized label \(text)")
            }
        }
        for child in view.subviews {check(child)}
    }
    static func paint(_ ground:NSView)->CGImage {
        ground.layoutSubtreeIfNeeded()
        guard let rep=ground.bitmapImageRepForCachingDisplay(in:ground.bounds) else {fatalError("No image context")}
        ground.cacheDisplay(in:ground.bounds,to:rep)
        return rep.cgImage!
    }
    static func write(_ image:CGImage,to url:URL) {
        let out=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(out,image,nil)
        precondition(CGImageDestinationFinalize(out))
    }
    static func motion(in window:NSWindow,at url:URL) {
        let ground=Background(frame:NSRect(x:0,y:0,width:352,height:52))
        window.setContentSize(ground.frame.size)
        window.contentView=ground
        let island=IslandView(frame:.zero)
        ground.addSubview(island)
        var state=readout()
        state.activity = .ready([state.activity.sessions[0]])
        island.render(state,at:placement,page:.folded)
        island.frame.origin.x=(ground.bounds.width-island.bounds.width)/2
        let indicator=Still(frame:island.right.frame)
        island.right.isHidden=true
        indicator.wing=island.right
        island.addSubview(indicator)
        let n=90
        let gif=CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,n,nil)!
        CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        for i in 0..<n {
            autoreleasepool {
                indicator.phase=Double(i)/Double(n)
                indicator.needsDisplay=true
                CGImageDestinationAddImage(gif,paint(ground),
                    [kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:IndicatorTiming.cycle/Double(n)]] as CFDictionary)
            }
        }
        precondition(CGImageDestinationFinalize(gif))
    }
    static func main() throws {
        let args=CommandLine.arguments
        let folder=URL(fileURLWithPath:args[1],isDirectory:true)
        let suffix=args[2]
        NSApplication.shared.setActivationPolicy(.prohibited)
        precondition(Language.isChinese==(suffix=="zh"),"Unexpected macOS language")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let sample=readout()
        var state=sample
        var rows=sample.activity.sessions
        rows[1].pending[0].nonblocking=true
        state.activity = .ready(rows)
        // Synthetic post and ID. This gallery has no network client or link handler.
        let posted=now.addingTimeInterval(-1200)
        let id=String((UInt64(posted.timeIntervalSince1970*1000)-1288834974657)<<22)
        let upcoming=ResetPost(id:id,link:"https://x.com/thsottiaux/status/"+id,date:posted,
                               text:"At 4pm PT tomorrow, something will be pressed. It takes 10 minutes to notice.")!
        precondition(upcoming.kind == .hint && upcoming.relevant(at:now))
        let rect=NSRect(x:0,y:0,width:868,height:470)
        let window=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        defer {window.close()}
        let ground=Background(frame:rect)
        window.contentView=ground
        let left=IslandView(frame:.zero),right=IslandView(frame:.zero)
        let card=ResetCard(key:"sample",expires:now.addingTimeInterval(5*86400))
        for (view,page) in [(left,NotchPage.reminders),(right,NotchPage.sessions)] {
            ground.addSubview(view)
            view.preferences.snapshot=QuotaSnapshot(scope:"demo",checked:now,weekly:state.weekly,cards:[card],shared:false)
            view.preferences.cardAlerts=true
            view.preferences.newsAlerts=true
            view.preferences.newsChecked=now
            view.preferences.latest=upcoming
            view.preferences.effect = .aurora
            view.render(state,at:placement,page:page)
            view.frame.origin.x = page == .reminders ? 25:446
            let fixed=Still(frame:view.right.frame)
            fixed.wing=view.right
            fixed.mode=state.activity.display
            view.right.isHidden=true
            view.addSubview(fixed)
            check(view)
        }
        precondition(left.motion.on && right.motion.isHidden)
        precondition(left.left.possibleReset && left.left.messageKind == .newPost)
        precondition(right.recent.rows[1]?.ignoreButton.isHidden == false)
        precondition(right.recent.rows.count==6 && right.recent.unread.count==1 && right.recent.waiting.count==1)
        precondition(Ink.width(left.refresh.label,Ink.type(12))>0)
        for item in left.reminders.effects {
            precondition(Ink.width(item.style.name,Ink.type(11.5,.medium))<item.bounds.width-6)
        }
        for issue in [QuotaError.noClient,.notSignedIn,.noWeeklyWindow,.timeout,.expired,.unavailable] {
            precondition(Ink.width(issue.text,Ink.type(12,.regular,digits:true))<226)
        }
        write(paint(ground),to:folder.appendingPathComponent("panels-"+suffix+".png"))
        let legend=Legend(with:sample)
        window.setContentSize(legend.frame.size)
        window.contentView=legend
        write(paint(legend),to:folder.appendingPathComponent("indicators-"+suffix+".png"))
        if suffix=="en" {motion(in:window,at:folder.appendingPathComponent("running.gif"))}
        print("PASS",suffix,"· simulated usage · six sample titles · motion toggle · 11 effect labels")
    }
}
