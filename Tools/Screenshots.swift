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
        list[0].action=SessionAction.labelFor(kind:"fileChange",status:"inProgress",detail:"",finished:false)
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
        let state=readout()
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
            view.preferences.newsAlerts=false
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
        precondition(right.recent.rows.count==6 && right.recent.unread.count==1 && right.recent.waiting.count==1)
        precondition(Ink.width(left.refresh.label,Ink.type(12))>0)
        for item in left.reminders.effects {
            precondition(Ink.width(item.style.name,Ink.type(11.5,.medium))<item.bounds.width-6)
        }
        for issue in [QuotaError.noClient,.notSignedIn,.noWeeklyWindow,.timeout,.expired,.unavailable] {
            precondition(Ink.width(issue.text,Ink.type(12,.regular,digits:true))<226)
        }
        write(paint(ground),to:folder.appendingPathComponent("panels-"+suffix+".png"))
        if suffix=="en" {motion(in:window,at:folder.appendingPathComponent("running.gif"))}
        print("PASS",suffix,"· simulated usage · six sample titles · motion toggle · 11 effect labels")
    }
}
