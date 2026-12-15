import AppKit

struct Placement: Equatable {
    static let rowHeight: CGFloat = 40
    static let headerHeight: CGFloat = 30
    static let listTop: CGFloat = 80
    static let footerHeight: CGFloat = 57
    let top: CGFloat
    let mid: CGFloat
    let cutout: CGFloat
    let height: CGFloat
    let side: CGFloat
    let bounds: CGRect
    let hasCameraGap: Bool
    var width: CGFloat { cutout + side * 2 }
    var expandedWidth: CGFloat { min(bounds.width - 12, max(width, 397)) }
    var maxListRows: Int {
        let available = top - bounds.minY - height - Self.listTop - Self.headerHeight - Self.footerHeight - 12
        return max(1, min(Readout.recentLimit, Int(available / Self.rowHeight)))
    }

    static func make(screen: NSRect, visible: NSRect, left: NSRect?, right: NSRect?, safe: CGFloat) -> Placement {
        if let left, let right, safe > 0, right.minX > left.maxX, left.width > 120, right.width > 120 {
            return Placement(top: screen.maxY, mid: (left.maxX + right.minX) * 0.5,
                             cutout: right.minX - left.maxX, height: safe, side: 44,
                             bounds: screen, hasCameraGap: true)
        }
        return Placement(top: visible.maxY, mid: screen.midX, cutout: 8, height: 31, side: 44,
                         bounds: screen, hasCameraGap: false)
    }
    static func current() -> Placement? {
        let all = NSScreen.screens
        let screenWithNotch = all.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil }
        guard let s = screenWithNotch ?? all.first else { return nil }
        return make(screen: s.frame, visible: s.visibleFrame, left: s.auxiliaryTopLeftArea,
                    right: s.auxiliaryTopRightArea, safe: s.safeAreaInsets.top)
    }
    func listHeight(rows:Int) -> CGFloat {
        Self.headerHeight + CGFloat(min(max(1,rows),maxListRows)) * Self.rowHeight
    }
    func frame(page: NotchPage, rows: Int) -> NSRect {
        guard page == .reminders else { return frame(expanded:page.open,rows:rows) }
        let h = min(height + 410, top - bounds.minY - 8)
        return NSRect(x:mid-expandedWidth/2, y:top-h, width:expandedWidth,height:h)
    }
    func frame(expanded: Bool, rows: Int) -> NSRect {
        let w = expanded ? expandedWidth : width
        let h = height + (expanded ? Self.listTop + listHeight(rows:rows) + Self.footerHeight : 0)
        return NSRect(x: mid - w/2, y: top - h, width: w, height: h)
    }
}
