import AppKit
import QuartzCore

extension IndicatorPlayback {
    /// Count connected runs and the widest clear sector in the actual cached alpha mask.
    static func validateTrail() {
        let mask=Wing.ringImage!
        let data=mask.dataProvider!.data!
        let pixels=CFDataGetBytePtr(data)!
        let half=Double(mask.width)*0.5
        var runs=[(visible:Bool,count:Int)]()
        // Start inside the long arc. Join it back across the wrap below.
        for i in 0..<3600 {
            let angle=Double(i)*Double.pi/1800
            let x=half-46.2*sin(angle)-0.5,y=half-46.2*cos(angle)-0.5
            func a(_ i:Int,_ j:Int)->Double {Double(pixels[j*mask.bytesPerRow+i*4+3])/255}
            let u=x-floor(x),v=y-floor(y),ix=Int(x),iy=Int(y)
            let alpha=(1-v)*((1-u)*a(ix,iy)+u*a(ix+1,iy))+v*((1-u)*a(ix,iy+1)+u*a(ix+1,iy+1))
            // Compare against the local half-height. A single fixed cutoff
            // shortens the darker end of the trail and widens the bright end.
            let tip=(1-Wing.ringGap)*360
            let fade=angle>Double.pi*1.94 ? 1:1-0.64*pow(min(1,Double(i)/10/(tip-9.3)),1.36)
            let visible=alpha>=fade*0.5
            if runs.last?.visible==visible {runs[runs.count-1].count+=1}
            else {runs.append((visible,1))}
        }
        if runs.count>1 && runs.first!.visible==runs.last!.visible {
            let end=runs.removeLast()
            runs[0].count+=end.count
        }
        let spans=runs.filter(\.visible).map{Double($0.count)/10}
        let gap=Double(runs.filter{!$0.visible}.map(\.count).max()!)/10
        print("Rotor arc widths (degrees)",spans,"largest gap",gap)
        precondition(spans.count==8 && zip(spans,spans.dropFirst()).allSatisfy{$0>$1})
        precondition(spans[0]/spans[1]<1.25 && spans[1]/spans[2]<1.3)
        precondition(abs(gap-Wing.ringGap*360)<1.0 && Wing.ringGap==1.0/16.0)
    }
    static func lights(_ view:IslandView,save url:URL,rest:(Double)->Void) throws {
        validateTrail()
        let origin=CACurrentMediaTime()
        var samples=[Sample]()
        var signals=IndicatorSignals()
        let times=LightScenario.timeline
        let gold=view.right.messageLight,blue=view.left.messageLight
        for phase in 0..<(times.count-1) {
            let (state,prefs)=LightScenario.model(phase)
            let mode=state.activity.display
            view.preferences=prefs
            let duration=times[phase+1]-times[phase]
            let start=CACurrentMediaTime()
            func sync(_ page:NotchPage = .folded) {
                view.render(state,at:placement,page:page)
                view.right.synchronize(breathing:true,origin:origin,clearHint:true)
                for wing in [view.left,view.right] {wing.synchronizeMessage(animated:true)}
            }
            sync()
            let ripple=signals.unread(state.activity,available:true,looking:false,now:state.now)
            precondition(ripple == (phase==1 || phase==4))
            if ripple {gold.ripple();gold.ripple()}
            if signals.needsInput(state.activity,now:state.now) {view.right.signalInput()}
            precondition((gold.breathing != nil) == (1...4).contains(phase))
            precondition((blue.breathing != nil) == (phase==1))
            precondition(blue.kind == (phase==1 ? .newPost:((2...3).contains(phase) ? .seenPost:nil)))
            precondition((view.right.spinAnimation != nil)==mode.spinning)
            precondition(view.left.spinAnimation==nil && view.left.breathAnimation==nil)
            if phase==1 {
                precondition(gold.position.x+blue.position.x==placement.side && gold.position.y==blue.position.y)
            }
            if phase==3 {
                precondition(blue.position.y==24 && view.left.attention == .threeDays)
            }
            CATransaction.flush()
            var refreshed=false
            while CACurrentMediaTime()-start<duration {
                let elapsed=CACurrentMediaTime()-start
                if !refreshed && elapsed>0.48 {
                    refreshed=true
                    sync(.sessions)
                    sync()
                    precondition((gold.rippling != nil)==ripple)
                }
                let digit=view.right.presentedTint
                let angle=view.right.presentedAngle
                let arc=view.right.presentedArcTint
                let valid = mode == .idle || (digit != nil && (digit!.redComponent>digit!.blueComponent)==mode.orange &&
                                   (!mode.spinning || (angle != nil && arc != nil)))
                if valid {
                    let l=Double(view.left.layer!.presentation()!.opacity)
                    let r=Double(view.right.layer!.presentation()!.opacity)
                    precondition(l>0.99 && r>0.99)
                    samples.append(Sample(at:times[phase]+elapsed,left:l,right:r,phase:phase,
                        cue:view.left.attention,blue:digit ?? Ink.activity(state.activity),angle:Double(angle ?? 0),
                        opacity:Double(view.right.digitOpacity),arc:arc,lamp:gold.attached ? gold.sample:nil,
                        post:blue.attached ? blue.sample:nil))
                } else if elapsed>0.14 {fatalError("Missing live number or running arc")}
                rest(0.008)
            }
            let part=samples.filter{$0.phase==phase}
            precondition(part.count>50)
            let dots=part.compactMap(\.lamp)
            let posts=part.compactMap(\.post)
            var waves=0,high=false
            var last:CGFloat=0
            for value in dots {
                if value.waveOpacity>0.6 && !high {waves+=1;high=true;last=0}
                if value.waveOpacity<0.08 {high=false}
                if high {
                    precondition(value.waveScale>=last-0.002)
                    last=value.waveScale
                }
            }
            let level=dots.map(\.intensity)
            print("Lights phase",phase,"samples",part.count,"waves",waves,
                  String(format:"intensity %.2f…%.2f",level.min() ?? 0,level.max() ?? 0))
            precondition(waves == (ripple ? 3:0))
            if (1...4).contains(phase) {
                precondition(level.min()!<0.45 && level.min()!>0.38 && level.max()!>0.97)
            }
            if phase==1 {
                precondition(posts.map(\.intensity).min()!<0.46 && posts.map(\.intensity).max()!>0.97)
            }
            if phase==2 || phase==3 {precondition(posts.suffix(50).allSatisfy{$0.intensity>0.99})}
            if phase==5 {
                precondition(!gold.attached && !blue.attached && dots.contains{(0.08...0.88).contains($0.opacity)})
            }
        }
        // A new arrival during the fade must survive the old completion.
        func render(_ phase:Int,_ enabled:Bool=true) {
            let (model,prefs)=LightScenario.model(phase)
            view.preferences=prefs
            view.render(model,at:placement,page:.folded)
            view.left.synchronizeMessage(animated:enabled)
            view.right.synchronizeMessage(animated:enabled)
            view.right.synchronize(breathing:enabled,origin:origin,clearHint:true)
            CATransaction.flush()
        }
        render(1)
        gold.ripple()
        rest(0.12)
        render(5)
        precondition(gold.fading && gold.rippling==nil)
        rest(0.05)
        render(1)
        gold.ripple()
        rest(0.38)
        precondition(gold.attached && !gold.fading && gold.breathing != nil && gold.rippling != nil)
        render(1,false)
        gold.ripple()
        precondition([blue,gold].allSatisfy{$0.attached && $0.breathing==nil && $0.rippling==nil && !$0.fading})
        render(3,false)
        precondition(blue.kind == .seenPost && gold.kind == .unread && view.left.attention == .threeDays)
        render(5,false)
        precondition(!gold.attached && !blue.attached)
        try samples.map(\.row).joined(separator:"\n").write(to:url,atomically:true,encoding:.utf8)
        print("PASS mirror lights, 3 s breathing, 3+3 ripples, expiry, fade interruption, reduced motion")
    }
}
