import AppKit

/// Keep one continuous strip. Offsets are in points, never a page index.
/// Only a deliberate selection can change the currently playing effect.
final class EffectShelf: NSScrollView {
    private let row = FlippedView(frame:.zero)
    let choices:[EffectChoice]
    private(set) var visibleChoices = [EffectChoice]()
    var onScroll:((CGFloat,CGFloat)->Void)?
    var offset:CGFloat { contentView.bounds.minX }
    var maximum:CGFloat { max(0,row.frame.width-contentView.bounds.width) }
    private let gap:CGFloat = 8
    private var previousSize = NSSize.zero
    private var selected:CompletionEffect?
    private var dragStart:CGFloat?
    private var dragOrigin:CGFloat = 0
    private var dragging = false
    private var stopMomentum = false
    private var residual:CGFloat = 0

    init(art:URL?) {
        choices=CompletionEffect.scenes.map{ EffectChoice($0,art:art) }
        super.init(frame:.zero)
        borderType = .noBorder
        hasHorizontalScroller = false
        hasVerticalScroller = false
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        contentInsets = NSEdgeInsets()
        contentView.drawsBackground = false
        documentView = row
        for card in choices {
            card.shelf = self
            row.addSubview(card)
        }
        setAccessibilityLabel(tr("完成特效，左右滑动浏览","Completion effects. Scroll horizontally to browse."))
    }
    required init?(coder:NSCoder) { fatalError("Programmatic view") }

    func configure(_ library:EffectLibrary, choice:CompletionEffect, reveal:Bool) {
        let list = choices.filter{ !library.hidden.contains($0.style) }
        let relayout = previousSize != bounds.size || visibleChoices.map(\.style) != list.map(\.style)
        if relayout {
            let anchor = visibleChoices.first { $0.frame.maxX > offset && list.contains($0) }
            let inset = (anchor?.frame.minX ?? 0)-offset
            suspend()
            previousSize = bounds.size
            visibleChoices=list
            let width=max(1,floor((bounds.width-2*gap)/3))
            row.frame=NSRect(x:0,y:0,width:max(bounds.width,CGFloat(list.count)*(width+gap)-gap),height:bounds.height)
            for card in choices {card.isHidden = library.hidden.contains(card.style)}
            for (i,card) in list.enumerated() {
                card.frame=NSRect(x:CGFloat(i)*(width+gap),y:0,width:width,height:bounds.height)
            }
            tile()
            position(anchor.map{$0.frame.minX-inset} ?? offset)
        }
        for card in choices {card.select(card.style==choice)}
        if reveal || selected != choice,let card=list.first(where:{$0.style==choice}) {
            revealCard(card)
        }
        selected=choice
    }
    func revealCard(_ card:EffectChoice) {
        guard !card.isHidden else {return}
        let visible=contentView.bounds
        if card.frame.minX < visible.minX {position(card.frame.minX)}
        else if card.frame.maxX > visible.maxX {position(card.frame.maxX-visible.width)}
    }
    private func position(_ value:CGFloat) {
        residual=0
        let limit=maximum
        let x=min(max(0,value),limit)
        contentView.scroll(to:NSPoint(x:x,y:0))
        reflectScrolledClipView(contentView)
        onScroll?(limit>0 ? offset/limit:0, min(1,contentView.bounds.width/max(1,row.frame.width)))
    }
    private func cancelClicks() {
        for c in choices { c.cancelPress();c.setHovered(false) }
    }
    func suspend() {
        dragStart=nil
        dragging=false
        stopMomentum=true
        cancelClicks()
    }
    func seek(_ fraction:CGFloat) {
        suspend()
        position(fraction*maximum)
    }
    func nudge(_ delta:CGFloat) {
        suspend()
        position(offset+delta)
    }
    func handleKey(_ event:NSEvent) -> Bool {
        switch event.keyCode {
        case 123:nudge(-48)
        case 124:nudge(48)
        case 115:seek(0)
        case 119:seek(1)
        default:return false
        }
        return true
    }
    override func keyDown(with event:NSEvent) {
        if !handleKey(event) {super.keyDown(with:event)}
    }
    func down(_ x:CGFloat) {
        stopMomentum=true
        dragging=false
        dragStart=x
        dragOrigin=offset
        residual=0
    }
    func dragged(_ x:CGFloat) {
        guard let start=dragStart else {return}
        if abs(x-start)>4 && !dragging { dragging=true;cancelClicks() }
        guard dragging else {return}
        position(dragOrigin+start-x)
    }
    @discardableResult func up(_ x:CGFloat)->Bool {
        guard dragStart != nil else {return false}
        dragged(x)
        let moved=dragging
        dragStart=nil
        dragging=false
        return moved
    }
    override func mouseDown(with event:NSEvent) { down(event.locationInWindow.x) }
    override func mouseDragged(with event:NSEvent) { dragged(event.locationInWindow.x) }
    override func mouseUp(with event:NSEvent) { up(event.locationInWindow.x) }
    override func scrollWheel(with event:NSEvent) {
        wheel(x:event.scrollingDeltaX,y:event.scrollingDeltaY,
              precise:event.hasPreciseScrollingDeltas,phase:event.phase,momentum:event.momentumPhase)
    }
    func wheel(x:CGFloat,y:CGFloat,precise:Bool,phase:NSEvent.Phase,momentum:NSEvent.Phase) {
        guard maximum>0 else { return }
        if phase.contains(.cancelled) {stopMomentum=true;return}
        if momentum.isEmpty {
            if phase.contains(.began) || !phase.contains(.ended) {stopMomentum=false}
        } else if stopMomentum {return}
        let delta=abs(x)>=abs(y) ? -x:-y
        guard abs(delta)>0.001 else {return}
        cancelClicks()
        dragStart=nil
        dragging=false
        // A clip view can align each step to a device pixel. Carry fractions
        // forward so a slow gesture still moves at the finger's speed.
        let destination=min(maximum,max(0,offset+residual+delta*(precise ? 1:22)))
        position(destination)
        residual=destination-offset
    }
}

/// A single thumb reflects the visible fraction and supports direct scrubbing.
final class ShelfPosition:TouchTarget {
    weak var shelf:EffectShelf?
    private(set) var fraction:CGFloat=0
    private var portion:CGFloat=1
    private var grab:CGFloat=0
    private var rail:NSRect {NSRect(x:5,y:bounds.midY-2,width:max(0,bounds.width-10),height:4)}
    private var handle:NSRect {
        let width=min(rail.width,max(26,rail.width*portion))
        return NSRect(x:rail.minX+(rail.width-width)*fraction,y:rail.midY-2.5,width:width,height:5)
    }
    override init(frame:NSRect) {
        super.init(frame:frame)
        identify(tr("浏览完成特效","Browse completion effects"))
        setAccessibilityRole(.slider)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
    }
    required init?(coder:NSCoder) {fatalError("Programmatic view")}
    func update(_ progress:CGFloat,visible:CGFloat) {
        fraction = min(1,max(0,progress))
        portion = visible
        isHidden=visible>=1
        setAccessibilityValue(Int((fraction*100).rounded()))
        needsDisplay=true
    }
    override func accessibilityPerformIncrement()->Bool {shelf?.nudge(48);return true}
    override func accessibilityPerformDecrement()->Bool {shelf?.nudge(-48);return true}
    override func scrollWheel(with event:NSEvent) {shelf?.scrollWheel(with:event)}
    override func mouseDown(with event:NSEvent) {
        let x=convert(event.locationInWindow,from:nil).x
        grab=(handle.minX...handle.maxX).contains(x) ? x-handle.minX:handle.width/2
        super.mouseDown(with:event)
        mouseDragged(with:event)
    }
    override func mouseDragged(with event:NSEvent) {
        let x=convert(event.locationInWindow,from:nil).x
        shelf?.seek((x-grab-rail.minX)/max(1,rail.width-handle.width))
    }
    override func mouseUp(with event:NSEvent) {
        mouseDragged(with:event)
        super.mouseUp(with:event)
    }
    override func draw(_ rect:NSRect) {
        Ink.box(rail,2,Ink.rule)
        Ink.box(handle,2.5,pressed || hot ? Ink.mint:Ink.soft.withAlphaComponent(0.7))
    }
}
final class ShuffleButton:TouchTarget {
    private(set) var on=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        identify(tr("随机播放","Shuffle"),tip:tr("每轮随机播放当前列表中的全部特效，再点一次恢复原选择","Play every visible effect once per cycle. Click again for the last selection."))
        setAccessibilityRole(.checkBox)
    }
    required init?(coder:NSCoder) {fatalError("Programmatic view")}
    func show(_ enabled:Bool) {
        on=enabled
        setAccessibilityValue(NSNumber(value:enabled))
        needsDisplay=true
    }
    override func draw(_ rect:NSRect) {
        let tint=on ? Ink.mint : (hot ? Ink.white:Ink.soft)
        Ink.box(bounds.insetBy(dx:1,dy:3),8,on ? Ink.mint.withAlphaComponent(0.15):Ink.rule)
        Ink.symbol("shuffle",center:NSPoint(x:14,y:bounds.midY),size:11,color:tint)
        Ink.text(tr("随机","Shuffle"),NSRect(x:26,y:0,width:42,height:bounds.height),Ink.type(11,.medium),tint,.center)
    }
}
