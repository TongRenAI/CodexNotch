import Foundation
import AppKit
import QuartzCore

/// Samples the native colour, rotation and opacity on an invisible panel.
/// No real notifications, user preferences, sidebar or account data are used.
@main struct IndicatorPlayback {
    struct Sample {
        let at:Double, left:Double, right:Double
        let phase:Int
        let cue:QuotaCue?,blue:NSColor
        let angle:Double
        var opacity=1.0
        var arc:NSColor?=nil
        var lamp:MessageLight.Sample?=nil
        var post:MessageLight.Sample?=nil
        var row:String {
            let ring=arc ?? blue
            let values=[Double(phase),at,left,right,Double(cue?.rawValue ?? -1),
                        Double(blue.redComponent),Double(blue.greenComponent),Double(blue.blueComponent),angle,opacity,
                        Double(ring.redComponent),Double(ring.greenComponent),Double(ring.blueComponent)]
            let extras=[lamp,post].flatMap { value -> [Double] in
                guard let value else {return [1,0,0,0]}
                return [Double(value.intensity),Double(value.waveScale),Double(value.waveOpacity),Double(value.opacity)]
            }
            return (values+extras).map {String($0)}.joined(separator:",")
        }
    }
    static func normalize(_ color:NSColor) -> Double {
        let p=Wing.activityColors
        return Double((color.redComponent-p.deep.redComponent)/(p.light.redComponent-p.deep.redComponent))
    }
    static func contrast(_ c:NSColor) -> Double {
        func linear(_ x:CGFloat)->Double {
            let v=Double(x)
            return v<=0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4)
        }
        let l=0.2126*linear(c.redComponent)+0.7152*linear(c.greenComponent)+0.0722*linear(c.blueComponent)
        return 1+l/0.05
    }
    static let placement = Placement.make(screen:NSRect(x:0,y:0,width:1512,height:982),
        visible:NSRect(x:0,y:0,width:1512,height:950),left:NSRect(x:0,y:950,width:665,height:32),
        right:NSRect(x:850,y:950,width:662,height:32),safe:32)
    static func state(_ phase:Int, percent:Int=76) -> Readout {
        let time=Date()
        let row=Session(id:"sample",name:"本机示例",project:"demo",started:time,updated:time,
                        status:phase<2 ? .running:.completed,readMarker:phase==2 || phase==3 ? .unread:.read)
        return Readout(activity:.ready([row]),weekly:Weekly(remaining:percent,resets:time.addingTimeInterval(86400),checked:time),
                       now:time)
    }
    static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let rect=placement.frame(page:.folded,rows:0)
        let window=NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.ignoresMouseEvents=true
        window.isOpaque=false
        window.hasShadow=false
        window.alphaValue=0
        let view=IslandView(frame:NSRect(origin:.zero,size:rect.size))
        window.contentView=view
        view.render(state(0),at:placement,page:.folded)
        window.orderFrontRegardless()
        defer {window.orderOut(nil);window.close()}
        func rest(_ seconds:Double) {
            let end=Date(timeIntervalSinceNow:seconds)
            while Date()<end { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.003)) }
        }
        rest(0.14)
        let origin=CACurrentMediaTime()
        var samples=[Sample]()
        var signals=IndicatorSignals()
        let when=Date()
        for (phase,length) in [3.6,3.6,2.7,2.7,1.0].enumerated() {
            let time=CACurrentMediaTime()
            let stateNow=state(phase)
            view.render(stateNow,at:placement,page:.folded)
            for wing in [view.left,view.right] {
                wing.synchronize(breathing:phase<2,origin:origin,clearHint:true)
                wing.synchronizeMessage(animated:true)
            }
            if phase==1 {view.left.hintOnce(.cardAdded);view.left.hintOnce(.cardAdded)}
            let pulse=signals.unread(stateNow.activity,available:true,looking:false,
                                     now:when.addingTimeInterval(phase>=3 ? 1800:0))
            precondition(pulse == (phase==2 || phase==3))
            if pulse {view.right.messageLight.ripple()}
            let active = phase<2
            guard (view.right.spinAnimation != nil)==active,view.left.spinAnimation==nil,
                view.left.breathAnimation==nil,(view.right.breathAnimation != nil)==active,
                view.left.shownCue == (phase==1 ? QuotaCue.cardAdded:nil)
            else { print("Unexpected spinner or palette",phase); exit(5) }
            CATransaction.flush()
            var refreshed=false
            while CACurrentMediaTime()-time<length {
                let elapsed=CACurrentMediaTime()-time
                if !refreshed && elapsed>0.5 {
                    // Simulate an updated quota and a panel page transition as the
                    // animations run. The simulated panel never appears on screen.
                    refreshed=true
                    view.render(state(phase,percent:75),at:placement,page:.reminders)
                    view.render(stateNow,at:placement,page:.folded)
                    for wing in [view.left,view.right] {
                        wing.synchronize(breathing:phase<2,origin:origin,clearHint:false)
                    }
                }
                guard let l=view.left.layer?.presentation(),let r=view.right.layer?.presentation() else {
                    print("Missing native presentation layer");exit(2)
                }
                guard view.left.presentedTint==nil,view.left.spinAnimation==nil,view.left.breathAnimation==nil else {
                    print("Activity leaked to quota");exit(11)
                }
                let blue=view.right.presentedTint
                let theta=view.right.presentedAngle
                if active && elapsed>0.11 && (blue==nil || theta==nil) {
                    print("Missing presentation colours or ring",phase);exit(6)
                }
                samples.append(Sample(at:CACurrentMediaTime()-origin,left:Double(l.opacity),right:Double(r.opacity),
                    phase:phase,cue:view.left.shownCue,blue:blue ?? Wing.activityColors.light,
                    angle:Double(theta ?? 0),lamp:view.right.messageLight.attached ? view.right.messageLight.sample:nil))
                rest(0.009)
            }
            let part=samples.filter{$0.phase==phase}
            let l=part.map(\.left),r=part.map(\.right)
            let b=part.map{normalize($0.blue)}
            var turns=0.0
            for pair in zip(part,part.dropFirst()) {
                let diff=pair.1.angle-pair.0.angle
                turns+=atan2(sin(diff),cos(diff))/(2*Double.pi)
            }
            func dips(_ values:[Double],under:Double)->Int {
                var count=0,low=false
                for n in values {
                    if n<under && !low {low=true;count+=1}
                    if n>under+0.04 {low=false}
                }
                return count
            }
            let pulses=(phase==2 || phase==3) ? dips(part.map{1-Double($0.lamp?.waveOpacity ?? 0)},under:0.45)
                                                   : dips(phase==1 ? l:r,under:0.70)
            print(String(format:"phase=%d count=%d left opacity=%.3f…%.3f blue=%.3f…%.3f turns=%.2f pulses=%d",
                         phase,part.count,l.min()!,l.max()!,b.min()!,b.max()!,turns,pulses))
            if active {
                let cB=part.map{contrast($0.blue)}
                guard b.min()!<0.02,b.max()!>0.98,dips(b,under:0.5)==1,
                      abs(turns-2)<0.09,cB.min()!>4.49,cB.max()!/cB.min()!>2.9
                else { print("Unexpected colour or turn",phase);exit(7) }
            } else if abs(turns)>0.01 { print("Spin after completion",phase);exit(8) }
            let clean:Bool
            switch phase {
            case 0:clean = l.min()!>0.99 && r.min()!>0.99 && pulses==0
            case 1:clean = pulses==3 && l.min()!>0.4 && l.min()!<0.48 && r.min()!>0.99
                         && part.first?.cue == .cardAdded && part.last?.cue == nil
            case 2,3:clean = pulses==3 && l.min()!>0.99 && r.min()!>0.99 &&
                    view.right.messageLight.breathing != nil && view.right.messageLight.rippling==nil
            default:clean = l.suffix(50).min()!>0.99 && r.suffix(50).min()!>0.99
            }
            if !clean { print("Unexpected opacity curve in phase",phase); exit(3) }
        }
        guard view.left.breathAnimation==nil,
              view.right.layer?.animation(forKey:Wing.hintKey)==nil else {exit(4)}
        for (percent,tone) in [(10,Ink.coral),(11,Ink.amber),(25,Ink.amber),(26,Ink.mint)] {
            let model=state(0,percent:percent)
            view.render(model,at:placement,page:.folded)
            view.left.synchronize(breathing:true,origin:origin,clearHint:true)
            view.right.synchronize(breathing:true,origin:origin,clearHint:true)
            guard Ink.quota(model)==tone,view.left.breathAnimation==nil,view.left.spinAnimation==nil,
                  view.right.spinAnimation != nil else { print("Quota warning or activity separation lost");exit(9) }
        }
        for (cue,tint) in [(QuotaCue.cardAdded,Ink.mint),(.sevenDays,Ink.amber),(.threeDays,Ink.coral),(.news,Ink.sky)] {
            view.left.attention = .sevenDays
            view.left.newsLight=cue == .news ? .newPost:nil
            view.left.hintOnce(cue)
            guard view.left.shownCue==cue, cue.tint==tint,
                  (cue == .news ? view.left.toolTip!.contains("未读"):view.left.toolTip==cue.caption),
                  view.left.layer?.animation(forKey:Wing.hintKey) != nil else {exit(12)}
            view.left.clearHint()
            guard view.left.shownCue == .sevenDays,view.left.layer?.animation(forKey:Wing.hintKey)==nil else {exit(13)}
        }
        view.left.newsLight=nil
        view.left.attention=nil
        for wing in [view.left,view.right] {wing.synchronize(breathing:false,origin:0,clearHint:true)}
        guard view.right.spinAnimation==nil,view.left.breathAnimation==nil,view.right.breathAnimation==nil else {exit(10)}
        print("PASS stationary quota · right-only breathing and spin · 3 independent hints · 4 event colours · warnings · idle static")
        if CommandLine.arguments.count>=2 {
            let url=URL(fileURLWithPath:CommandLine.arguments[1])
            let series=samples.map(\.row).joined(separator:"\n")
            try series.write(to:url,atomically:true,encoding:.utf8)
        }
        if CommandLine.arguments.count>=3 {
            try waiting(view,save:URL(fileURLWithPath:CommandLine.arguments[2]),rest:rest)
        }
        if CommandLine.arguments.count>=4 {
            try lights(view,save:URL(fileURLWithPath:CommandLine.arguments[3]),rest:rest)
        }
    }
    static func waiting(_ view:IslandView,save url:URL,rest:(Double)->Void) throws {
        let origin=CACurrentMediaTime()
        var samples=[Sample]()
        var signals=IndicatorSignals()
        let times=WaitingScenario.timeline
        for phase in 0..<5 {
            let state=WaitingScenario.state(phase)
            let mode=state.activity.display
            let start=CACurrentMediaTime()
            let duration=times[phase+1]-times[phase]
            func sync(_ page:NotchPage) {
                view.render(state,at:placement,page:page)
                for wing in [view.left,view.right] {
                    wing.synchronize(breathing:true,origin:origin,clearHint:page == .sessions)
                }
            }
            sync(.folded)
            let blink=signals.needsInput(state.activity,now:state.now)
            precondition(blink == (phase==1 || phase==3))
            if blink {view.right.signalInput()}
            CATransaction.flush()
            var refreshed=false
            while CACurrentMediaTime()-start<duration {
                let elapsed=CACurrentMediaTime()-start
                if !refreshed && elapsed>0.45 {
                    refreshed=true
                    sync(.sessions)
                    sync(.folded)
                    precondition(!signals.needsInput(state.activity,now:state.now))
                    precondition((view.right.inputAnimation != nil)==blink)
                }
                let digit=view.right.presentedTint
                let theta=view.right.presentedAngle
                let arc=view.right.presentedArcTint
                if let digit, (!mode.spinning || (theta != nil && arc != nil)),
                   (digit.redComponent>digit.blueComponent)==mode.orange {
                    let l=Double(view.left.layer!.presentation()!.opacity)
                    let r=Double(view.right.layer!.presentation()!.opacity)
                    let opacity=Double(view.right.digitOpacity)
                    precondition(l>0.99 && r>0.99 && view.left.breathAnimation==nil)
                    if mode.spinning {precondition(arc!.blueComponent>arc!.redComponent)}
                    precondition(mode.spinning==(view.right.spinAnimation != nil))
                    samples.append(Sample(at:times[phase]+elapsed,left:l,right:r,phase:phase,cue:nil,blue:digit,
                                          angle:Double(theta ?? 0),opacity:opacity,arc:arc))
                } else if elapsed>0.14 {fatalError("Missing native transition for phase \(phase)")}
                rest(0.008)
            }
            let rows=samples.filter{$0.phase==phase}
            precondition(rows.count>30 && rows.last!.opacity>0.99)
            var turns=0.0,dips=0,low=false
            for row in rows {
                if row.opacity<0.62 && !low {dips+=1;low=true}
                if row.opacity>0.85 {low=false}
            }
            for (x,y) in zip(rows,rows.dropFirst()) {
                let d=y.angle-x.angle
                turns+=atan2(sin(d),cos(d))/(2*Double.pi)
            }
            let expected=mode.spinning ? (rows.last!.at-rows.first!.at)/IndicatorTiming.turn:0
            let green=rows.map{$0.blue.greenComponent}
            print(String(format:"wait phase=%d samples=%d turns=%.2f flashes=%d green=%.2f…%.2f",
                         phase,rows.count,turns,dips,green.min()!,green.max()!))
            precondition(abs(turns-expected)<0.06 && dips==(blink ? 3:0))
            if phase==1 {
                precondition(green.min()!<0.35 && green.max()!>0.69)
                precondition(rows.map{contrast($0.blue)}.min()!>4.49)
            }
            precondition(view.right.inputAnimation==nil)
        }
        // Return to blue immediately even in the middle of a three-flash cue.
        view.render(WaitingScenario.state(1),at:placement,page:.folded)
        view.right.synchronize(breathing:true,origin:origin,clearHint:false)
        view.right.signalInput()
        precondition(view.right.inputAnimation != nil && view.right.spinAnimation==nil)
        view.render(WaitingScenario.state(4),at:placement,page:.folded)
        view.right.synchronize(breathing:true,origin:origin,clearHint:false)
        precondition(view.right.inputAnimation==nil && view.right.spinAnimation != nil)
        view.render(WaitingScenario.state(3),at:placement,page:.folded)
        view.right.synchronize(breathing:false,origin:0,clearHint:true)
        view.right.signalInput()
        precondition(view.right.inputAnimation==nil && view.right.breathAnimation==nil && view.right.spinAnimation==nil)
        try samples.map(\.row).joined(separator:"\n").write(to:url,atomically:true,encoding:.utf8)
        print("PASS waiting orange · blue rotor isolated · 3+3 flashes · immediate reply · no motion when disabled")
    }
}
