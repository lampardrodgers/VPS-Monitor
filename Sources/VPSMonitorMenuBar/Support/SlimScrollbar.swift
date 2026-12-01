import AppKit
import SwiftUI

/// Replaces macOS's default wide/legacy vertical scroller with a slim overlay
/// capsule so the panel keeps full card width and a subtle indicator even when
/// an external mouse is attached.
final class SlimOverlayScroller: NSScroller {
    private static let trackWidth: CGFloat = 8
    private static let knobWidth: CGFloat = 3.5
    private static let trailingInset: CGFloat = 2
    private static let verticalInset: CGFloat = 3
    private static let minimumKnobHeight: CGFloat = 24

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override var wantsUpdateLayer: Bool { false }

    override class func scrollerWidth(
        for controlSize: NSControl.ControlSize,
        scrollerStyle: NSScroller.Style
    ) -> CGFloat {
        trackWidth
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // Keep the track transparent so no heavy gutter appears over the panel.
    }

    override func drawKnob() {
        guard knobProportion > 0, knobProportion < 1 else { return }
        let knobRect = rect(for: .knob)
        guard !knobRect.isEmpty else { return }

        let availableHeight = max(0, bounds.height - Self.verticalInset * 2)
        let targetHeight = min(
            availableHeight,
            max(Self.minimumKnobHeight, knobRect.height - Self.verticalInset * 2)
        )
        let clampedY = min(
            max(knobRect.minY + Self.verticalInset, Self.verticalInset),
            max(Self.verticalInset, bounds.height - Self.verticalInset - targetHeight)
        )
        let slimRect = NSRect(
            x: max(0, bounds.maxX - Self.knobWidth - Self.trailingInset),
            y: clampedY,
            width: Self.knobWidth,
            height: targetHeight
        )
        let radius = Self.knobWidth / 2
        let path = NSBezierPath(roundedRect: slimRect, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.28).setFill()
        path.fill()
    }
}

struct SlimScrollbarConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> SlimScrollbarObserverView {
        SlimScrollbarObserverView()
    }

    func updateNSView(_ nsView: SlimScrollbarObserverView, context: Context) {
        nsView.configureEnclosingScrollView()
    }
}

final class SlimScrollbarObserverView: NSView {
    private weak var configuredScrollView: NSScrollView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollerStyleChange),
            name: NSScroller.preferredScrollerStyleDidChangeNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleScrollerStyleChange() {
        configureEnclosingScrollView()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        configureEnclosingScrollView()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureEnclosingScrollView()
    }

    override func layout() {
        super.layout()
        configureEnclosingScrollView()
    }

    func configureEnclosingScrollView() {
        guard let scrollView = enclosingScrollView ?? ancestorScrollView() else { return }
        configuredScrollView = scrollView

        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        if !scrollView.hasVerticalScroller {
            scrollView.hasVerticalScroller = true
        }
        if scrollView.hasHorizontalScroller {
            scrollView.hasHorizontalScroller = false
        }
        if !scrollView.autohidesScrollers {
            scrollView.autohidesScrollers = true
        }

        if !(scrollView.verticalScroller is SlimOverlayScroller) {
            let existing = scrollView.verticalScroller
            let scroller = SlimOverlayScroller(frame: existing?.frame ?? NSRect(x: 0, y: 0, width: 8, height: 100))
            scroller.controlSize = .small
            scroller.scrollerStyle = .overlay
            scroller.target = existing?.target
            scroller.action = existing?.action
            if let existing {
                scroller.doubleValue = existing.doubleValue
                scroller.knobProportion = existing.knobProportion
            }
            scrollView.verticalScroller = scroller
        } else if let scroller = scrollView.verticalScroller {
            if scroller.scrollerStyle != .overlay {
                scroller.scrollerStyle = .overlay
            }
            if scroller.controlSize != .small {
                scroller.controlSize = .small
            }
        }
        scrollView.verticalScroller?.needsDisplay = true
    }

    private func ancestorScrollView() -> NSScrollView? {
        var current = superview
        while let view = current {
            if let scrollView = view as? NSScrollView {
                return scrollView
            }
            current = view.superview
        }
        return nil
    }
}
