import Foundation

/// AppKit uses global screen coordinates, including negative display origins.
enum PopoverLayout {
    static func contentSize(in visibleFrame: CGRect) -> CGSize {
        CGSize(width: min(640, max(1, visibleFrame.width - 32)),
               height: min(490, max(1, visibleFrame.height - 32)))
    }

    static func constrainedFrame(_ frame: CGRect, within visibleFrame: CGRect) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let width = min(frame.width, max(1, bounds.width))
        let height = min(frame.height, max(1, bounds.height))
        return CGRect(x: min(max(frame.minX, bounds.minX), bounds.maxX - width),
                      y: min(max(frame.minY, bounds.minY), bounds.maxY - height),
                      width: width, height: height)
    }
}
