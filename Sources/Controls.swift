import AppKit
import QuartzCore

extension QuotaCue {
    var tint:NSColor {
        switch self {
        case .cardAdded: return Ink.mint
        case .sevenDays: return Ink.amber
        case .threeDays: return Ink.coral
        case .news: return Ink.sky
        }
    }
}

final class Wing: TouchTarget {
    enum Kind { case quota, activity }
    let kind: Kind
    private var readout = Readout()
    var attention:QuotaCue?
    var newsLight:MessageLight.Kind?
    var possibleReset = false
    let messageLight=MessageLight()
    private var lightsEnabled=false
    private var lightsManaged=false
    var messageKind:MessageLight.Kind? {
        if kind == .quota {return newsLight ?? (attention == .news ? .newPost:nil)}
        return readout.readStateAvailable && readout.activity.unreadCount>0 ? .unread:nil
    }
    private var cardCue:QuotaCue? {
        if let cue=transientCue,cue != .news {return cue}
        return attention == .news ? nil:attention
    }
    // Mirror both lights, keeping the 44 pt wings and the two number centers fixed.
    var lightPosition:CGPoint {
        let x=bounds.midX+(kind == .quota ? -11:11)
        let y=min(8,bounds.midY)
        return CGPoint(x:x,y:kind == .quota && cardCue != nil ? bounds.height-y:y)
    }
    func synchronizeMessage(animated:Bool) {
        lightsEnabled=animated
        lightsManaged=true
        let reliable:Bool
        if case .ready=readout.activity {reliable=readout.readStateAvailable} else {reliable=false}
        messageLight.display(messageKind,at:lightPosition,in:layer,
                             animated:animated && (kind == .quota || reliable))
    }
    func suspendMessage() {
        lightsManaged=false
        lightsEnabled=false
        messageLight.suspend()
    }
    private var transientCue:QuotaCue?
    private var hintSerial=0
    var shownCue:QuotaCue? { transientCue ?? attention }
    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame:.zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    // The number reports requests independently of the blue running arc.
    static let activityColors = (light:NSColor(rgb:0x9EDBFF),deep:NSColor(rgb:0x1471E6))
    static let waitingColors = (light:NSColor(rgb:0xFFB553),deep:NSColor(rgb:0xDB5610))
    private struct MaskKey:Equatable {
        let text:String
        let bounds:NSRect
        let scale:CGFloat
        let hover:Bool
    }
    private var lastMask:MaskKey?
    private var motion=ActivityDisplay.idle
    private var running:Bool {motion != .idle}
    static let inputKey="codex.attention"
    private let inkLayer=CALayer()
    private let shape=CALayer()
    private let rotor=CALayer()
    private let arc=CALayer()
    private static let turnKey="codex.turn"
    var spinAnimation:CAAnimation? {rotor.animation(forKey:Self.turnKey)}
    var presentedAngle:CGFloat? {
        guard let transform=rotor.presentation()?.transform else {return nil}
        return atan2(transform.m12,transform.m11)
    }
    var digitOpacity:Float { inkLayer.presentation()?.opacity ?? inkLayer.opacity }
    var inputAnimation:CAAnimation? {inkLayer.animation(forKey:Self.inputKey)}
    var presentedArcTint:NSColor? {
        guard let rgb=rotor.presentation()?.backgroundColor else {return nil}
        return NSColor(cgColor:rgb)?.usingColorSpace(.sRGB)
    }
    static let breathKey = "codex.breathe"
    static let hintKey = "codex.hint"
    var breathAnimation:CAAnimation? { inkLayer.animation(forKey:Self.breathKey) }
    var presentedTint:NSColor? {
        guard let rgb=inkLayer.presentation()?.backgroundColor else {return nil}
        return NSColor(cgColor:rgb)?.usingColorSpace(.sRGB)
    }
    private static let ringSide:CGFloat=30
    static let ringGap=1.0/16.0
    // Clockwise from the 12 o'clock tip. Arc lengths are in points along
    // the centerline. The solid lead is followed by seven tapered dashes
    // with real gaps so the direction is visible even in a paused frame.
    static let ringImage:CGImage? = {
        // Oversample the fine circular sweep. It turns as a single cached mask,
        // independently of the stationary digits. No redraw timer is needed.
        let size=Int(ringSide*4)
        let radius=11.55
        let length=2*Double.pi*radius
        // Include both round caps in the sweep. The remaining gap is 22.5°.
        let head=1.075,tip=0.80
        let tail=length*(1-ringGap)-head-tip
        // Measured edge to edge, including the round caps. Keep the first
        // two strokes close in length, then taper evenly to a single dot.
        let widths = [11.8,10.2,8.65,7.12,5.65,4.20,2.90,2*tip]
        let caps = [head,1.045,1.01,0.97,0.93,0.89,0.845,tip]
        let gap = (length*(1-ringGap)-widths.reduce(0,+))/Double(widths.count-1)
        var edge = -head
        let trail:[(start:Double,end:Double,half:Double)] = zip(widths,caps).map { width,half in
            defer {edge += width+gap}
            return (edge+half,edge+width-half,half)
        }
        var pixels=[UInt8](repeating:0,count:size*size*4)
        for y in 0..<size {
            for x in 0..<size {
                let dx=(Double(x)+0.5-Double(size)*0.5)/4
                let dy=(Double(y)+0.5-Double(size)*0.5)/4
                let d=abs(hypot(dx,dy)-radius)
                if d>1.2 {continue}
                var behind=atan2(-dx,-dy)*radius
                if behind < -1.3 {behind+=length}
                var alpha=0.0
                for segment in trail {
                    let endDistance=max(0,segment.start-behind,behind-segment.end)
                    if endDistance>1.2 {continue}
                    let amount=min(1,max(0,0.5+4*(segment.half-hypot(d,endDistance))))
                    let fade=1.0-0.64*pow(max(0,behind)/tail,1.36)
                    alpha=max(alpha,amount*fade)
                }
                let value=UInt8((alpha*255).rounded())
                let start=(x+size*y)*4
                for k in 0..<4 {pixels[start+k]=value}
            }
        }
        guard let data=CGDataProvider(data:Data(pixels) as CFData) else {return nil}
        return CGImage(width:size,height:size,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*size,
                 space:CGColorSpace(name:CGColorSpace.sRGB)!,
                 bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
                 provider:data,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }()
    private func placeRing() {
        let size=Self.ringSide
        rotor.bounds=CGRect(x:0,y:0,width:size,height:size)
        rotor.position=center
        rotor.contentsScale=4
        arc.frame=rotor.bounds
        arc.contentsScale=4
        arc.contents=Self.ringImage
        rotor.mask=arc
    }
    private func startRotation(layer:CALayer,origin:CFTimeInterval) {
        guard kind == .activity,Self.ringImage != nil else {return}
        placeRing()
        if rotor.superlayer !== layer {layer.addSublayer(rotor)}
        let start=rotor.convertTime(origin,from:nil)
        rotor.backgroundColor=Self.activityColors.light.cgColor
        rotor.add(Self.breathingAnimation(start:start),forKey:Self.breathKey)
        let turn=CABasicAnimation(keyPath:"transform.rotation.z")
        turn.fromValue=0
        turn.toValue=2*Double.pi
        turn.beginTime=start
        turn.duration=IndicatorTiming.turn
        turn.repeatCount = .infinity
        turn.timingFunction=CAMediaTimingFunction(name:.linear)
        rotor.add(turn,forKey:Self.turnKey)
    }

    private var label:String {
        kind == .quota ? (readout.visibleQuota.map {String($0.remaining)} ?? "—") : readout.activity.counter
    }
    private var center:NSPoint {NSPoint(x:bounds.midX+(kind == .quota ? 3.5:-3.5),y:bounds.midY)}
    private var radius:CGFloat {min(11.25,bounds.height/2-3)}

    // Used in the active mask and the off-screen, sampled animation preview.
    private func drawInk(_ tone:NSColor, number:NSColor, encircled:Bool=false) {
        let box=NSRect(x:center.x-16,y:center.y-12,width:32,height:24)
        if kind == .quota {
            let value=readout.visibleQuota?.remaining ?? 0
            Ink.ring(center,radius,CGFloat(value)/100,tone,thickness:hot ? 2.5:2,track:false)
        }
        let size:CGFloat
        if kind == .quota {size=label.count==3 ? 8.75:10.75}
        else if encircled {size=label.count==3 ? 8.8:(label.count==2 ? 12:14.5)}
        else {size=label.count==3 ? 12.5:16}
        let weight:NSFont.Weight=kind == .activity && hot ? .bold:.semibold
        Ink.text(label,box,Ink.type(size,weight,digits:true),number,.center)
    }
    private func rebuildMask() -> Bool {
        let scale=window?.backingScaleFactor ?? layer?.contentsScale ?? 2
        let key=MaskKey(text:label,bounds:bounds,scale:scale,hover:hot)
        if key==lastMask {return true}
        let w=Int(ceil(bounds.width*scale)),h=Int(ceil(bounds.height*scale))
        guard w>0,h>0,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else {return false}
        ctx.translateBy(x:0,y:CGFloat(h))
        ctx.scaleBy(x:scale,y:-scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        drawInk(.white,number:.white,encircled:kind == .activity)
        NSGraphicsContext.restoreGraphicsState()
        guard let mask=ctx.makeImage() else {return false}
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkLayer.frame=bounds
        inkLayer.contentsScale=scale
        shape.frame=inkLayer.bounds
        shape.contentsScale=scale
        shape.contents=mask
        inkLayer.mask=shape
        if rotor.superlayer != nil {placeRing()}
        CATransaction.commit()
        lastMask=key
        return true
    }
    override func setHovered(_ value:Bool) {
        super.setHovered(value)
        if running { _=rebuildMask() }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if running { _=rebuildMask() }
    }
    static func breathingAnimation(start:CFTimeInterval,waiting:Bool=false) -> CABasicAnimation {
        let pair=waiting ? waitingColors:activityColors
        let wave=CABasicAnimation(keyPath:"backgroundColor")
        wave.fromValue=pair.light.cgColor
        wave.toValue=pair.deep.cgColor
        wave.duration=(waiting ? IndicatorTiming.inputCycle:IndicatorTiming.cycle)/2
        wave.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
        wave.autoreverses=true
        wave.repeatCount = .infinity
        wave.beginTime=start
        return wave
    }
    static func hintAnimation(at start:CFTimeInterval,input:Bool=false) -> CAKeyframeAnimation {
        let period=input ? IndicatorTiming.inputPulse:IndicatorTiming.pulse
        let hint=CAKeyframeAnimation(keyPath:"opacity")
        hint.duration=period*Double(IndicatorTiming.count)
        hint.beginTime=start
        let steps=IndicatorTiming.count*48
        let strength=input ? 0.74:IndicatorTiming.strength
        hint.values=(0...steps).map { sample -> NSNumber in
            let t=hint.duration*Double(sample)/Double(steps)
            let dip=0.5*(1-cos(2*Double.pi*t/period))
            return NSNumber(value:1-strength*dip)
        }
        return hint
    }
    func synchronize(breathing:Bool,origin:CFTimeInterval,clearHint:Bool) {
        guard let layer else {return}
        let next:ActivityDisplay = kind == .activity && breathing && rebuildMask() ? readout.activity.display:.idle
        let active=next != .idle
        if motion != next || (active && (breathAnimation == nil || inkLayer.superlayer !== layer)) ||
            (next.spinning && spinAnimation == nil) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if active {
                if inkLayer.superlayer !== layer {layer.addSublayer(inkLayer)}
                if motion.orange != next.orange || breathAnimation == nil {
                    inkLayer.backgroundColor=(next.orange ? Self.waitingColors : Self.activityColors).light.cgColor
                    let begin=next.orange ? CACurrentMediaTime():origin
                    inkLayer.add(Self.breathingAnimation(start:inkLayer.convertTime(begin,from:nil),
                                                           waiting:next.orange),forKey:Self.breathKey)
                }
            } else {
                inkLayer.removeAllAnimations()
                inkLayer.removeFromSuperlayer()
                inkLayer.backgroundColor=nil
            }
            if next.spinning {
                if !motion.spinning || spinAnimation==nil {startRotation(layer:layer,origin:origin)}
            } else {
                rotor.removeAllAnimations()
                rotor.removeFromSuperlayer()
                rotor.backgroundColor=nil
            }
            if !next.orange {inkLayer.removeAnimation(forKey:Self.inputKey)}
            if running != active { self.clearHint() }
            motion=next
            needsDisplay=true
            CATransaction.commit()
        }
        if clearHint {self.clearHint()}
    }
    /// Never blink the blue rotor or the quota ring for an input request.
    func signalInput() {
        guard kind == .activity,motion.orange,inputAnimation==nil else {return}
        let start=inkLayer.convertTime(CACurrentMediaTime(),from:nil)
        inkLayer.add(Self.hintAnimation(at:start,input:true),forKey:Self.inputKey)
    }
    func clearHint() {
        if layer?.animation(forKey:Self.hintKey) != nil {layer?.removeAnimation(forKey:Self.hintKey)}
        if transientCue != nil {
            hintSerial += 1
            transientCue=nil
            refresh(readout)
        }
    }
    func hintOnce(_ cue:QuotaCue) {
        guard let layer,kind == .quota,!running,
              layer.animation(forKey:Self.hintKey)==nil else {return}
        let start=layer.convertTime(CACurrentMediaTime(),from:nil)
        let animation=Self.hintAnimation(at:start)
        // Card and public-post lights can be present at the same time.
        transientCue=cue
        hintSerial += 1
        let ticket=hintSerial
        refresh(readout)
        DispatchQueue.main.asyncAfter(deadline:.now()+animation.duration) { [weak self] in
            guard let self,self.hintSerial == ticket else {return}
            self.transientCue=nil
            self.refresh(self.readout)
        }
        layer.add(animation,forKey:Self.hintKey)
    }

    func refresh(_ state: Readout) {
        readout = state
        var caption = kind == .quota ? tr("本周剩余 \(state.quotaLabel)","\(state.quotaLabel) of the weekly limit left") : state.activity.caption
        if kind == .activity, case .ready = state.activity {
            let count = state.activity.unreadCount
            caption += !state.readStateAvailable ? tr("，未读状态暂不可用",", read status unavailable")
                : (count > 0 ? tr("，\(count) 个未读会话",", \(count) unread") : tr("，没有未读会话",", all read"))
        }
        var details=[String]()
        if kind == .quota {
            if let cue=cardCue {details.append(cue.caption)}
            if let light=messageKind {
                if possibleReset {
                    details.append(light == .seenPost ? tr("可能重置，线索已读","Possible reset, hint read"):tr("可能重置，有未读线索","Possible reset, unread hint"))
                } else {
                    details.append(light == .seenPost ? tr("公开重置消息已读，仍有效","Reset news read and still current"):tr("有未读的公开重置消息","Unread reset news"))
                }
            } else if shownCue == .news {details.append(QuotaCue.news.caption)}
            if !details.isEmpty {caption += Language.separator+details.joined(separator:Language.separator)}
        }
        let action = kind == .activity ? tr("最近会话","Recent threads") : tr("额度与提醒","Usage & alerts")
        identify(tr("Codex，\(caption)，点按查看\(action)","Codex, \(caption). Open \(action)"),tip:kind == .activity ? caption : (details.isEmpty ? action+tr("和完成特效"," and completion effects"):details.joined(separator:Language.separator)))
        if lightsManaged {synchronizeMessage(animated:lightsEnabled)}
        needsDisplay = true
    }
    private func drawTrack() {
        if kind == .activity {
            if readout.activity.display == .waiting {
                Ink.ring(center,radius,1,Ink.waiting.withAlphaComponent(0.84),thickness:hot ? 2:1.6,track:false)
            }
            return
        }
        Ink.ring(center,radius,0,.clear,thickness:hot ? 2.5:2)
        if let cue=cardCue {
            Ink.box(NSRect(x:bounds.midX-13.25,y:min(8,bounds.midY)-2.25,width:4.5,height:4.5),2.25,cue.tint)
        }
    }
    private func drawRing(_ tint:NSColor,angle:CGFloat) {
        guard let context=NSGraphicsContext.current?.cgContext,let image=Self.ringImage else {return}
        let size=Self.ringSide
        let rect=CGRect(x:-size/2,y:-size/2,width:size,height:size)
        context.saveGState()
        context.translateBy(x:center.x,y:center.y)
        context.rotate(by:angle)
        context.scaleBy(x:1,y:-1)
        context.clip(to:rect,mask:image)
        context.setFillColor(tint.cgColor)
        context.fill(rect)
        context.restoreGState()
    }
    func drawStatic(tint:NSColor?=nil,angle:CGFloat?=nil,arcTint:NSColor?=nil,digitOpacity:CGFloat=1,
                    light:MessageLight.Sample=MessageLight.Sample(),includeLight:Bool=true) {
        drawTrack()
        if let tint {
            drawInk(tint,number:tint.withAlphaComponent(digitOpacity),
                    encircled:angle != nil || (kind == .activity && readout.activity.display.orange))
            if kind == .activity,let angle,readout.activity.display.spinning {
                drawRing(arcTint ?? (readout.activity.display == .mixed ? Ink.sky:tint),angle:angle)
            }
        } else if kind == .quota {
            let tone=Ink.quota(readout)
            let alert=readout.stale || (readout.visibleQuota?.remaining ?? 100)<=25
            drawInk(tone,number:alert ? tone:Ink.white)
        } else {
            let tone=Ink.activity(readout.activity)
            drawInk(tone,number:tone,encircled:readout.activity.display.orange)
            if readout.activity.display == .mixed {drawRing(Ink.sky,angle:.pi/3)}
        }
        if includeLight,let kind=messageKind {MessageLight.draw(kind,at:lightPosition,sample:light)}
    }
    override func draw(_ dirtyRect:NSRect) {
        if !running {drawStatic(includeLight:!messageLight.attached)} else {drawTrack()}
    }
}

final class Action: TouchTarget {
    var symbol: String? { didSet { needsDisplay = true } }
    let label: String
    init(_ label: String, symbol: String? = nil, hint: String? = nil) {
        self.label = label
        self.symbol = symbol
        super.init(frame: .zero)
        identify(label, tip: hint)
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }
    override func draw(_ dirtyRect: NSRect) {
        if hot || pressed { Ink.box(bounds.insetBy(dx: 1,dy: 1),7,pressed ? Ink.rule : Ink.hover) }
        let ink = hot ? Ink.white : Ink.soft
        if let symbol {
            Ink.symbol(symbol, center: NSPoint(x:bounds.midX,y:bounds.midY), size: 13, color: ink)
        } else {
            Ink.text(label,bounds,Ink.type(12,.medium),ink,.center)
        }
    }
}
