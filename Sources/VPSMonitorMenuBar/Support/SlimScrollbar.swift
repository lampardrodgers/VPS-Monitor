import AppKit
import SwiftUI

/// Hides AppKit's native NSScroller (avoiding macOS legacy thick scrollbars and
/// NSScrollerImp sublayer ghosting) and draws a single slim overlay capsule
/// synchronized with the enclosing NSScrollView.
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
    private weak var observedClipView: NSClipView?
    private weak var observedDocumentView: NSView?
    private weak var indicatorView: SlimScrollIndicatorView?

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

    @objc private func handleScrollerStyleChange() {
        configureEnclosingScrollView()
    }

    @objc private func handleScrollGeometryChange(_ notification: Notification) {
        let isScrollEvent = notification.name == NSView.boundsDidChangeNotification
        updateIndicator(flash: isScrollEvent)
    }

    func configureEnclosingScrollView() {
        guard let scrollView = enclosingScrollView ?? ancestorScrollView() else { return }
        configuredScrollView = scrollView

        // Completely suppress AppKit's built-in scrollers so only our single
        // slim capsule indicator is rendered.
        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        if scrollView.hasVerticalScroller {
            scrollView.hasVerticalScroller = false
        }
        if scrollView.hasHorizontalScroller {
            scrollView.hasHorizontalScroller = false
        }
        if let scroller = scrollView.verticalScroller {
            scroller.isHidden = true
            scroller.alphaValue = 0
        }

        let clipView = scrollView.contentView
        if observedClipView !== clipView {
            if let oldClip = observedClipView {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.boundsDidChangeNotification,
                    object: oldClip
                )
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: oldClip
                )
            }
            clipView.postsBoundsChangedNotifications = true
            clipView.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleScrollGeometryChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: clipView
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleScrollGeometryChange(_:)),
                name: NSView.frameDidChangeNotification,
                object: clipView
            )
            observedClipView = clipView
        }

        let docView = scrollView.documentView
        if observedDocumentView !== docView {
            if let oldDoc = observedDocumentView {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: oldDoc
                )
            }
            if let docView {
                docView.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleScrollGeometryChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: docView
                )
            }
            observedDocumentView = docView
        }

        let indicator: SlimScrollIndicatorView
        if let existing = scrollView.subviews.first(where: { $0 is SlimScrollIndicatorView }) as? SlimScrollIndicatorView {
            indicator = existing
        } else {
            let created = SlimScrollIndicatorView(frame: scrollView.bounds)
            created.autoresizingMask = [.width, .height]
            scrollView.addSubview(created, positioned: .above, relativeTo: nil)
            indicator = created
        }
        indicator.frame = scrollView.bounds
        indicatorView = indicator
        updateIndicator(flash: false)
    }

    private func updateIndicator(flash: Bool) {
        guard let scrollView = configuredScrollView,
              let indicator = indicatorView,
              let documentView = scrollView.documentView else { return }

        indicator.frame = scrollView.bounds
        let clipBounds = scrollView.contentView.bounds
        let viewportHeight = clipBounds.height
        let contentHeight = documentView.frame.height
        guard viewportHeight > 0, contentHeight > viewportHeight + 1 else {
            indicator.hide()
            return
        }

        let maxOffset = contentHeight - viewportHeight
        let rawOffset = clipBounds.origin.y
        let rawProgress = maxOffset > 0 ? rawOffset / maxOffset : 0
        let progress = scrollView.contentView.isFlipped ? rawProgress : (1 - rawProgress)
        let clampedProgress = min(1, max(0, progress))
        let visibleRatio = min(1, max(0, viewportHeight / contentHeight))

        indicator.update(visibleRatio: visibleRatio, progress: clampedProgress, flash: flash)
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

private final class SlimScrollIndicatorView: NSView {
    private static let thumbWidth: CGFloat = 3.5
    private static let trailingInset: CGFloat = 3
    private static let verticalInset: CGFloat = 6
    private static let minimumThumbHeight: CGFloat = 26
    private static let idleOpacity: Float = 0.22
    private static let activeOpacity: Float = 0.65

    private let thumbLayer = CALayer()
    private var fadeWorkItem: DispatchWorkItem?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        thumbLayer.cornerRadius = Self.thumbWidth / 2
        thumbLayer.opacity = 0
        thumbLayer.actions = [
            "position": NSNull(),
            "bounds": NSNull(),
            "frame": NSNull(),
            "backgroundColor": NSNull(),
        ]
        layer?.addSublayer(thumbLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateThumbColor()
    }

    func hide() {
        fadeWorkItem?.cancel()
        fadeWorkItem = nil
        thumbLayer.opacity = 0
    }

    func update(visibleRatio: CGFloat, progress: CGFloat, flash: Bool) {
        updateThumbColor()
        let trackHeight = max(0, bounds.height - Self.verticalInset * 2)
        guard trackHeight > 0 else {
            hide()
            return
        }

        let thumbHeight = min(trackHeight, max(Self.minimumThumbHeight, trackHeight * visibleRatio))
        let travel = max(0, trackHeight - thumbHeight)
        let y = Self.verticalInset + travel * progress
        let x = max(0, bounds.width - Self.thumbWidth - Self.trailingInset)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumbLayer.frame = CGRect(x: x, y: y, width: Self.thumbWidth, height: thumbHeight)
        CATransaction.commit()

        if flash {
            thumbLayer.opacity = Self.activeOpacity
            fadeWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.35)
                self.thumbLayer.opacity = Self.idleOpacity
                CATransaction.commit()
            }
            fadeWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
        } else if thumbLayer.opacity == 0 {
            thumbLayer.opacity = Self.idleOpacity
        }
    }

    private func updateThumbColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            thumbLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.55).cgColor
        }
    }
}
