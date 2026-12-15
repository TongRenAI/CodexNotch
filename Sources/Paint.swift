import AppKit

extension NSColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 255)/255, green: CGFloat((rgb >> 8) & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: alpha)
    }
}
enum Ink {
    static let white = NSColor(rgb: 0xF5F7FB)
    static let soft = NSColor(rgb: 0xADB1BB)
    static let dim = NSColor(rgb: 0x989DAA)
    static let rule = NSColor(rgb: 0x292B30)
    static let mint = NSColor(rgb: 0x65E3BE)
    static let sky = NSColor(rgb: 0x83BEFF)
    static let unread = NSColor(rgb: 0xFFC060)
    static let waiting = NSColor(rgb: 0xFF903C)
    static let amber = NSColor(rgb: 0xFFD080)
    static let coral = NSColor(rgb: 0xFF897D)
    static let hover = NSColor(rgb: 0x232529)
    static func activity(_ value: Activity) -> NSColor {
        switch value {
        case .unavailable: return amber
        case .loading: return dim
        case .ready where value.display.orange: return waiting
        case .ready where !value.running.isEmpty: return sky
        case .ready: return value.unreadCount > 0 ? unread : dim
        }
    }
    static func quota(_ state: Readout) -> NSColor {
        guard let q = state.visibleQuota else { return state.problem == nil ? dim : amber }
        if state.stale { return amber }
        switch q.remaining {
        case ...10: return coral
        case ...25: return amber
        default: return mint
        }
    }

    static func type(_ size: CGFloat, _ weight: NSFont.Weight = .regular, digits: Bool = false) -> NSFont {
        digits ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    }
    static func text(_ value: String, _ frame: NSRect, _ font: NSFont, _ color: NSColor,
                     _ align: NSTextAlignment = .left, cut: NSLineBreakMode = .byTruncatingTail) {
        let p = NSMutableParagraphStyle()
        p.alignment = align
        p.lineBreakMode = cut
        let s = NSAttributedString(string: value, attributes: [.font: font,.foregroundColor:color,.paragraphStyle:p])
        let h = ceil(s.size().height)
        s.draw(in: NSRect(x: frame.minX, y: (frame.midY - h/2).rounded(.toNearestOrAwayFromZero), width: frame.width, height: h+2))
    }
    static func width(_ value: String, _ font: NSFont) -> CGFloat {
        ceil((value as NSString).size(withAttributes:[.font:font]).width)
    }
    static func box(_ frame: NSRect, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).fill()
    }
    static func ring(_ center: NSPoint, _ radius: CGFloat, _ fraction: CGFloat, _ tint: NSColor,
                     thickness: CGFloat = 2, track: Bool = true) {
        if track {
            let bg = NSBezierPath(ovalIn: NSRect(x: center.x-radius,y: center.y-radius,width: radius*2,height: radius*2))
            bg.lineWidth = thickness
            NSColor(rgb: 0x3C4044).setStroke()
            bg.stroke()
        }
        if fraction > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: -90,
                          endAngle: -90 + min(1,fraction)*360, clockwise: false)
            arc.lineWidth = thickness
            arc.lineCapStyle = .round
            tint.setStroke()
            arc.stroke()
        }
    }
    static func symbol(_ name: String, center: NSPoint, size: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size,weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        else { return }
        let w = icon.size.width, h = icon.size.height
        icon.draw(in: NSRect(x: center.x-w/2,y: center.y-h/2,width: w,height: h), from: .zero,
                  operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

class TouchTarget: NSControl {
    var invoke: (() -> Void)?
    var secondary: (() -> Void)?
    private var tracking: NSTrackingArea?
    private(set) var hot = false
    private(set) var pressed = false
    var tracksOwnHover: Bool { true }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old); tracking = nil }
        guard tracksOwnHover else { return }
        let t = NSTrackingArea(rect: bounds, options:[.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner:self, userInfo:nil)
        tracking = t
        addTrackingArea(t)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    func setHovered(_ value: Bool) {
        guard hot != value else { return }
        hot = value
        needsDisplay = true
    }
    func cancelPress() {
        guard pressed else { return }
        pressed = false
        needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) { if tracksOwnHover { setHovered(true) } }
    override func mouseExited(with event: NSEvent) { if tracksOwnHover { setHovered(false) } }
    override func rightMouseDown(with event: NSEvent) { secondary?() }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let secondary { secondary(); return }
        pressed = true
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let shouldInvoke = pressed && bounds.contains(convert(event.locationInWindow, from:nil))
        pressed = false
        needsDisplay = true
        if shouldInvoke { invoke?() }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 49 { invoke?() }
        else { super.keyDown(with:event) }
    }
    override func accessibilityPerformPress() -> Bool { invoke?(); return true }
    func identify(_ label: String, tip: String? = nil) {
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        toolTip = tip
    }
}
