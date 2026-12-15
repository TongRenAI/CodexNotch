import AppKit
import QuartzCore

/// A small light outside the numeric mask. Its clocks never drive the wing,
/// the digits, the running arc, or the alert on the opposite side.
final class MessageLight {
    enum Kind {
        case unread, newPost, seenPost
        var tint:NSColor {self == .unread ? Ink.unread:Ink.sky}
        var radius:CGFloat {self == .unread ? 3.0:2.55}
        var moves:Bool {self != .seenPost}
    }
    struct Sample {
        var intensity:CGFloat=1
        var waveScale:CGFloat=0
        var waveOpacity:CGFloat=0
        var opacity:CGFloat=1
    }
    static let waveRadius:CGFloat=7.15
    private static let side:CGFloat=16
    private static let breathing="codex.message.breathe"
    private static let ripple="codex.message.ripple"
    private static let fade="codex.message.fade"
    private let group=CALayer()
    private let face=CALayer()
    private let wave=CAShapeLayer()
    private(set) var kind:Kind?
    private(set) var moves=false
    private var generation=0
    var attached:Bool {group.superlayer != nil}
    var breathing:CAAnimation? {face.animation(forKey:Self.breathing)}
    var rippling:CAAnimation? {wave.animation(forKey:Self.ripple)}
    var fading:Bool {group.animation(forKey:Self.fade) != nil}
    var position:CGPoint {group.position}
    var sample:Sample {
        let scale=wave.presentation()?.transform.m11 ?? 0
        return Sample(intensity:CGFloat(face.presentation()?.opacity ?? face.opacity),
                      waveScale:scale,waveOpacity:CGFloat(wave.presentation()?.opacity ?? wave.opacity),
                      opacity:CGFloat(group.presentation()?.opacity ?? group.opacity))
    }
    init() {
        let size=Self.side
        group.bounds=CGRect(x:0,y:0,width:size,height:size)
        group.zPosition=2
        face.frame=group.bounds
        face.contentsScale=4
        wave.frame=group.bounds
        wave.contentsScale=4
        wave.fillColor=nil
        wave.lineWidth=1.2
        wave.path=CGPath(ellipseIn:group.bounds.insetBy(dx:size/2-Self.waveRadius,dy:size/2-Self.waveRadius),
                         transform:nil)
        wave.opacity=0
        group.addSublayer(wave)
        group.addSublayer(face)
    }

    // Shared sRGB artwork for the live, cached 4x layers and the preview.
    private static func paint(_ kind:Kind,point p:CGPoint,context c:CGContext) {
        let r=kind.radius
        let circle=CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2)
        let tint=kind.tint
        if kind == .seenPost {
            c.setStrokeColor(tint.cgColor)
            c.setLineWidth(1.25)
            c.strokeEllipse(in:circle.insetBy(dx:0.35,dy:0.35))
            return
        }
        let space=CGColorSpace(name:CGColorSpace.sRGB)!
        let halo:[CGColor]=[0.56,0.24,0].map{tint.withAlphaComponent($0).cgColor}
        if let gradient=CGGradient(colorsSpace:space,colors:halo as CFArray,locations:[0,0.38,1]) {
            c.drawRadialGradient(gradient,startCenter:p,startRadius:r*0.8,endCenter:p,endRadius:r*2.28,options:[])
        }
        c.setFillColor(tint.cgColor)
        c.fillEllipse(in:circle)
        let center=kind == .unread ? NSColor(rgb:0xFFF1B2):NSColor(rgb:0xD0E9FF)
        if let gradient=CGGradient(colorsSpace:space,colors:[center.cgColor,tint.cgColor] as CFArray,locations:[0,1]) {
            c.drawRadialGradient(gradient,startCenter:p,startRadius:0,endCenter:p,endRadius:r*0.92,options:[])
        }
    }
    private static let images:[Kind:CGImage]={
        let size=Int(side*4)
        var result=[Kind:CGImage]()
        for value in [Kind.unread,.newPost,.seenPost] {
            guard let c=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,
                                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {continue}
            c.scaleBy(x:4,y:4)
            paint(value,point:CGPoint(x:side/2,y:side/2),context:c)
            result[value]=c.makeImage()
        }
        return result
    }()
    static func draw(_ kind:Kind,at point:CGPoint,sample:Sample=Sample()) {
        guard let c=NSGraphicsContext.current?.cgContext else {return}
        c.saveGState()
        defer {c.restoreGState()}
        if sample.waveOpacity>0.001 {
            let r=waveRadius*sample.waveScale
            c.setAlpha(sample.opacity*sample.waveOpacity)
            c.setLineWidth(1.2*sample.waveScale)
            c.setStrokeColor(kind.tint.cgColor)
            c.strokeEllipse(in:CGRect(x:point.x-r,y:point.y-r,width:2*r,height:2*r))
        }
        c.setAlpha(sample.opacity*sample.intensity)
        paint(kind,point:point,context:c)
    }

    func display(_ value:Kind?,at point:CGPoint,in parent:CALayer?,animated:Bool) {
        guard let parent,let value,let art=Self.images[value] else {
            hide(animated:animated && parent != nil && value==nil)
            return
        }
        let active=animated && value.moves
        if group.superlayer===parent && kind==value && group.position==point && moves==active &&
           !fading && group.opacity>0 && (!active || breathing != nil) {return}
        generation &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        if group.superlayer !== parent {parent.addSublayer(group)}
        group.removeAnimation(forKey:Self.fade)
        group.position=point
        group.opacity=1
        face.contents=art
        wave.strokeColor=value.tint.cgColor
        if !active || kind != value {wave.removeAllAnimations()}
        if active {
            if breathing==nil || kind != value {
                let light=CABasicAnimation(keyPath:"opacity")
                light.fromValue=1.0
                light.toValue=0.42
                light.duration=IndicatorTiming.lightCycle*0.5
                light.autoreverses=true
                light.repeatCount = .infinity
                light.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
                face.add(light,forKey:Self.breathing)
            }
        } else {face.removeAllAnimations()}
        kind=value
        moves=active
    }
    /// Three outward sweeps. Arrivals in the same burst share a single animation.
    func ripple() {
        guard attached,moves,kind == .unread,rippling==nil,!fading else {return}
        let spread=CABasicAnimation(keyPath:"transform.scale")
        spread.fromValue=0.43
        spread.toValue=1.0
        spread.duration=IndicatorTiming.wavePeriod
        spread.timingFunction=CAMediaTimingFunction(name:.easeOut)
        let alpha=CAKeyframeAnimation(keyPath:"opacity")
        alpha.values=[0,1,0.87,0.44,0]
        alpha.keyTimes=[0,0.09,0.38,0.7,1]
        alpha.duration=spread.duration
        let animation=CAAnimationGroup()
        animation.animations=[spread,alpha]
        animation.duration=spread.duration
        animation.repeatCount=Float(IndicatorTiming.count)
        wave.add(animation,forKey:Self.ripple)
    }
    private func hide(animated:Bool) {
        guard attached else {return}
        if animated && fading {return}
        generation &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        let from=face.presentation()?.opacity ?? face.opacity
        face.removeAllAnimations()
        wave.removeAllAnimations()
        moves=false
        if animated && kind == .unread && group.opacity>0 {
            let dismiss=CABasicAnimation(keyPath:"opacity")
            dismiss.fromValue=from
            dismiss.toValue=0
            dismiss.duration=IndicatorTiming.lightFade
            group.opacity=0
            group.add(dismiss,forKey:Self.fade)
            let ticket=generation
            DispatchQueue.main.asyncAfter(deadline:.now()+dismiss.duration+0.03) { [weak self] in
                guard let self,self.generation==ticket else {return}
                self.hide(animated:false)
            }
        } else {
            group.removeAllAnimations()
            group.removeFromSuperlayer()
            kind=nil
        }
    }
    func suspend() {hide(animated:false)}
}
