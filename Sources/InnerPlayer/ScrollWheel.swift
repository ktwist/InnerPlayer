import AppKit
import SwiftUI

extension View {
    /// Calls `action` with scroll-wheel / two-finger trackpad movement while the pointer is over
    /// this view, and stops the scroll from reaching anything else.
    /// Deltas are in points, in the direction the fingers / wheel moved: up and right are positive,
    /// whether or not "natural scrolling" is on.
    func onScrollWheel(_ action: @escaping (_ dx: CGFloat, _ dy: CGFloat) -> Void) -> some View {
        background(ScrollWheelReader(action: action))
    }
}

private struct ScrollWheelReader: NSViewRepresentable {
    let action: (CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> ScrollWheelView {
        let view = ScrollWheelView()
        view.action = action
        return view
    }

    func updateNSView(_ view: ScrollWheelView, context: Context) {
        view.action = action
    }
}

/// Sits behind a SwiftUI control (never takes clicks) and watches scroll events over its area.
final class ScrollWheelView: NSView {
    var action: ((CGFloat, CGFloat) -> Void)?
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        } else if monitor == nil {
            // Local event monitors run on the main thread.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                nonisolated(unsafe) let event = event
                let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
                return handled ? nil : event
            }
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor,
              bounds.contains(convert(event.locationInWindow, from: nil)) else { return false }
        // Ignore the trackpad's inertia after the fingers lift: controls stop when you stop.
        if !event.momentumPhase.isEmpty { return true }
        var dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {  // mouse wheel: deltas are in lines
            dx *= 10
            dy *= 10
        }
        // Convert to the direction the fingers / wheel physically moved (up and right positive).
        if event.isDirectionInvertedFromDevice {
            dy = -dy
        } else {
            dx = -dx
        }
        action?(dx, dy)
        return true
    }
}
