import SwiftUI
import UIKit
import VPSMonitorCore

/// Native UICollectionView-backed card list with buttery-smooth 120fps interactive
/// vertical reordering (rounded card lift + blue highlight border + haptics + auto-scroll).
/// Supports BOTH:
/// - Main screen: normal tap to open detail, pull-to-refresh, AND long-press any card to reorder.
/// - Reorder mode (`isCompactReorderMode == true`): compact cards with instant right-handle drag
///   AND short long-press anywhere on the card.
struct ReorderableServerCollectionView<Header: View>: UIViewRepresentable {
    let items: [MonitoredInstance]
    let headerSignature: String
    let isCompactReorderMode: Bool
    let allowsReordering: Bool
    let displayName: (MonitoredInstance) -> String
    let countryCode: (MonitoredInstance) -> String?
    let effectiveResetTime: (MonitoredInstance) -> Date?
    let header: Header
    let onSelect: (MonitoredInstance) -> Void
    let onRefresh: () async -> Void
    let onCommitOrder: ([MonitoredInstance]) -> Void

    init(
        items: [MonitoredInstance],
        headerSignature: String,
        isCompactReorderMode: Bool,
        allowsReordering: Bool,
        displayName: @escaping (MonitoredInstance) -> String,
        countryCode: @escaping (MonitoredInstance) -> String?,
        effectiveResetTime: @escaping (MonitoredInstance) -> Date?,
        @ViewBuilder header: () -> Header,
        onSelect: @escaping (MonitoredInstance) -> Void,
        onRefresh: @escaping () async -> Void,
        onCommitOrder: @escaping ([MonitoredInstance]) -> Void
    ) {
        self.items = items
        self.headerSignature = headerSignature
        self.isCompactReorderMode = isCompactReorderMode
        self.allowsReordering = allowsReordering
        self.displayName = displayName
        self.countryCode = countryCode
        self.effectiveResetTime = effectiveResetTime
        self.header = header()
        self.onSelect = onSelect
        self.onRefresh = onRefresh
        self.onCommitOrder = onCommitOrder
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = Self.makeLayout(isCompact: isCompactReorderMode)
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        if #available(iOS 26.0, *) {
            collectionView.topEdgeEffect.style = .soft
        }
        collectionView.contentInsetAdjustmentBehavior = .automatic
        collectionView.keyboardDismissMode = .onDrag
        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator
        collectionView.accessibilityIdentifier = isCompactReorderMode ? "reorderCollectionView" : "serverCollectionView"
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: Coordinator.headerReuseID)
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: Coordinator.cardReuseID)

        if !isCompactReorderMode {
            let refreshControl = UIRefreshControl()
            refreshControl.addTarget(
                context.coordinator,
                action: #selector(Coordinator.handleRefresh(_:)),
                for: .valueChanged
            )
            collectionView.refreshControl = refreshControl
        }

        // Long-press anywhere on a card lifts & drags smoothly (never fights ScrollView!)
        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = isCompactReorderMode ? 0.14 : 0.30
        longPress.allowableMovement = 14
        longPress.cancelsTouchesInView = true
        longPress.delegate = context.coordinator
        collectionView.addGestureRecognizer(longPress)
        context.coordinator.longPressGesture = longPress

        // In compact reorder mode, also allow 0ms instant drag on the right grip handle zone
        if isCompactReorderMode {
            let handlePan = UIPanGestureRecognizer(
                target: context.coordinator,
                action: #selector(Coordinator.handleGripPan(_:))
            )
            handlePan.maximumNumberOfTouches = 1
            handlePan.delegate = context.coordinator
            collectionView.addGestureRecognizer(handlePan)
            context.coordinator.gripPanGesture = handlePan
        }

        context.coordinator.collectionView = collectionView
        context.coordinator.syncFromParent(self, forceReload: true)
        return collectionView
    }

    func updateUIView(_ collectionView: UICollectionView, context: Context) {
        context.coordinator.syncFromParent(self, forceReload: false)
    }

    private static func makeLayout(isCompact: Bool) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { sectionIndex, _ in
            if sectionIndex == 0 {
                let itemSize = NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1.0),
                    heightDimension: .estimated(120)
                )
                let item = NSCollectionLayoutItem(layoutSize: itemSize)
                let group = NSCollectionLayoutGroup.vertical(layoutSize: itemSize, subitems: [item])
                let section = NSCollectionLayoutSection(group: group)
                section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16)
                return section
            } else {
                let estimatedHeight: CGFloat = isCompact ? 66 : 122
                let itemSize = NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1.0),
                    heightDimension: isCompact ? .absolute(66) : .estimated(estimatedHeight)
                )
                let item = NSCollectionLayoutItem(layoutSize: itemSize)
                let group = NSCollectionLayoutGroup.vertical(layoutSize: itemSize, subitems: [item])
                let section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = 10
                section.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 16, bottom: 28, trailing: 16)
                return section
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        static var headerReuseID: String { "HeaderCell" }
        static var cardReuseID: String { "ServerCardCell" }

        var parent: ReorderableServerCollectionView
        weak var collectionView: UICollectionView?
        weak var longPressGesture: UILongPressGestureRecognizer?
        weak var gripPanGesture: UIPanGestureRecognizer?

        private var items: [MonitoredInstance] = []
        private var isDragging = false
        private var isPullRefreshing = false
        private var pendingEndRefreshOnRelease = false
        private var pendingReloadAfterRefresh = false
        private var lastHeaderSignature = ""
        private var lastItemsSignature = ""
        private weak var liftedCell: UICollectionViewCell?
        private var lastProposedIndexPath: IndexPath?
        private var dragTouchOffsetY: CGFloat = 0
        private var dragLockedX: CGFloat = 0
        private var lastTargetY: CGFloat = .nan
        private let selectionFeedback = UISelectionFeedbackGenerator()
        private let impactMedium = UIImpactFeedbackGenerator(style: .medium)
        private let impactLight = UIImpactFeedbackGenerator(style: .light)

        init(parent: ReorderableServerCollectionView) {
            self.parent = parent
            self.items = parent.items
        }

        private func computeItemsSignature(for list: [MonitoredInstance], parent: ReorderableServerCollectionView) -> String {
            list.map { item in
                let name = parent.displayName(item)
                let flag = parent.countryCode(item) ?? ""
                let reset = parent.effectiveResetTime(item)?.timeIntervalSince1970 ?? 0
                let used = item.observation.quotaNumber("traffic_used_bytes") ?? -1
                return "\(item.id)|\(name)|\(flag)|\(reset)|\(item.observation.observedAt)|\(used)|\(item.observation.status ?? "")"
            }.joined(separator: ";")
        }

        func syncFromParent(_ newParent: ReorderableServerCollectionView, forceReload: Bool) {
            self.parent = newParent
            guard !isDragging else { return }

            let nextItemsSig = computeItemsSignature(for: newParent.items, parent: newParent)
            let nextHeaderSig = newParent.headerSignature
            let itemsChanged = forceReload || nextItemsSig != lastItemsSignature
            let headerChanged = forceReload || nextHeaderSig != lastHeaderSignature

            guard itemsChanged || headerChanged else { return }

            self.items = newParent.items
            lastItemsSignature = nextItemsSig
            lastHeaderSignature = nextHeaderSig

            if isPullRefreshing {
                // Defer reload until UIRefreshControl finishes collapsing so pull-to-refresh never freezes halfway.
                pendingReloadAfterRefresh = true
                return
            }

            if forceReload {
                collectionView?.reloadData()
            } else {
                UIView.performWithoutAnimation {
                    if itemsChanged {
                        collectionView?.reloadSections(IndexSet(integer: 1))
                    }
                    if headerChanged {
                        // Update the header in place: reloading it would drop the search field's focus.
                        collectionView?.reconfigureItems(at: [IndexPath(item: 0, section: 0)])
                    }
                }
            }
        }

        // MARK: - Pull to Refresh

        @objc func handleRefresh(_ control: UIRefreshControl) {
            guard !isPullRefreshing else { return }
            isPullRefreshing = true
            pendingEndRefreshOnRelease = false
            pendingReloadAfterRefresh = false
            let startedAt = Date.now

            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.parent.onRefresh()
                // Keep spinner alive briefly so fast responses feel smooth instead of snapping abruptly.
                let elapsed = Date.now.timeIntervalSince(startedAt)
                if elapsed < 0.35 {
                    try? await Task.sleep(for: .seconds(0.35 - elapsed))
                }
                if let cv = self.collectionView, cv.isDragging {
                    // Wait until finger lifts before ending refresh so UIKit never freezes halfway.
                    self.pendingEndRefreshOnRelease = true
                } else {
                    await self.finishPullRefresh(control)
                }
            }
        }

        private func finishPullRefresh(_ control: UIRefreshControl) async {
            control.endRefreshing()
            // Allow UIRefreshControl collapse animation to complete cleanly before reloading cells.
            try? await Task.sleep(for: .milliseconds(280))
            if let cv = collectionView, !cv.isDragging, !cv.isTracking {
                let topY = -cv.adjustedContentInset.top
                if abs(cv.contentOffset.y - topY) > 0.5 && cv.contentOffset.y < topY + 24 {
                    cv.setContentOffset(CGPoint(x: cv.contentOffset.x, y: topY), animated: true)
                    try? await Task.sleep(for: .milliseconds(220))
                }
            }
            isPullRefreshing = false
            pendingEndRefreshOnRelease = false
            if pendingReloadAfterRefresh {
                pendingReloadAfterRefresh = false
                guard let cv = collectionView else { return }
                let wasAtTop = !cv.isDragging && !cv.isTracking
                    && cv.contentOffset.y < -cv.adjustedContentInset.top + 24
                UIView.performWithoutAnimation {
                    cv.reloadData()
                    cv.layoutIfNeeded()
                    // The bounce-back may still be animating. Unlike assigning contentOffset, this cancels it,
                    // so the list cannot drift a few points past the top after the reload.
                    if wasAtTop {
                        cv.setContentOffset(CGPoint(x: cv.contentOffset.x, y: -cv.adjustedContentInset.top), animated: false)
                    }
                }
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard pendingEndRefreshOnRelease, let control = collectionView?.refreshControl else { return }
            pendingEndRefreshOnRelease = false
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.finishPullRefresh(control)
            }
        }

        // MARK: - Gesture Recognizer Delegate

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.allowsReordering, let cv = collectionView else { return false }
            let location = gestureRecognizer.location(in: cv)
            guard let indexPath = cv.indexPathForItem(at: location), indexPath.section == 1 else {
                return false
            }
            if gestureRecognizer === gripPanGesture {
                // Only hijack immediate pan on the right-side 64pt grip zone so left swipes scroll normally.
                guard let cell = cv.cellForItem(at: indexPath) else { return false }
                let localPoint = gestureRecognizer.location(in: cell)
                return localPoint.x >= cell.bounds.width - 64
            }
            return true
        }

        // MARK: - Interactive Rounded-Card Movement

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            handleInteractiveGesture(gesture)
        }

        @objc func handleGripPan(_ gesture: UIPanGestureRecognizer) {
            handleInteractiveGesture(gesture)
        }

        private func handleInteractiveGesture(_ gesture: UIGestureRecognizer) {
            guard let cv = collectionView, parent.allowsReordering else { return }
            let location = gesture.location(in: cv)

            switch gesture.state {
            case .began:
                guard let indexPath = cv.indexPathForItem(at: location), indexPath.section == 1 else { return }
                guard let cell = cv.cellForItem(at: indexPath) else { return }
                // Capture exact finger-to-center offset BEFORE interactive movement starts so the card
                // never snaps or jerks toward the finger on the first movement tick.
                dragTouchOffsetY = cell.center.y - location.y
                dragLockedX = cell.center.x
                lastTargetY = cell.center.y
                cell.contentView.alpha = 1.0
                guard cv.beginInteractiveMovementForItem(at: indexPath) else { return }
                isDragging = true
                lastProposedIndexPath = indexPath
                impactMedium.prepare()
                selectionFeedback.prepare()
                impactMedium.impactOccurred(intensity: 0.75)
                applyLiftStyle(to: cell, lifted: true)
                liftedCell = cell

            case .changed:
                guard isDragging else { return }
                let targetY = location.y + dragTouchOffsetY
                guard lastTargetY.isNaN || abs(targetY - lastTargetY) >= 0.5 else { return }
                lastTargetY = targetY
                cv.updateInteractiveMovementTargetPosition(CGPoint(x: dragLockedX, y: targetY))

            case .ended:
                guard isDragging else { return }
                cv.endInteractiveMovement()
                finishLift()

            case .cancelled, .failed:
                guard isDragging else { return }
                cv.cancelInteractiveMovement()
                finishLift()

            default:
                break
            }
        }

        private func finishLift() {
            if let cell = liftedCell {
                applyLiftStyle(to: cell, lifted: false)
            }
            liftedCell = nil
            lastProposedIndexPath = nil
            dragTouchOffsetY = 0
            lastTargetY = .nan
            isDragging = false
            impactLight.impactOccurred(intensity: 0.6)
        }

        private func applyLiftStyle(to cell: UICollectionViewCell, lifted: Bool) {
            let cornerRadius = ServerCardView.cornerRadius
            let isDark = cell.traitCollection.userInterfaceStyle == .dark
            cell.backgroundColor = .clear
            cell.layer.masksToBounds = false
            cell.contentView.layer.cornerRadius = cornerRadius
            cell.contentView.layer.cornerCurve = .continuous
            cell.contentView.layer.masksToBounds = true
            cell.layer.shadowPath = UIBezierPath(
                roundedRect: cell.bounds,
                cornerRadius: cornerRadius
            ).cgPath

            // Critically damped ease-out (no spring overshoot) so lifting feels calm and rock-steady.
            UIView.animate(
                withDuration: lifted ? 0.16 : 0.18,
                delay: 0,
                options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
            ) {
                if lifted {
                    cell.contentView.transform = CGAffineTransform(scaleX: 1.018, y: 1.018)
                    cell.contentView.layer.borderWidth = 1.5
                    cell.contentView.layer.borderColor = UIColor.systemBlue.withAlphaComponent(0.85).cgColor
                    cell.layer.shadowColor = UIColor.black.cgColor
                    cell.layer.shadowOpacity = isDark ? 0.42 : 0.16
                    cell.layer.shadowRadius = 16
                    cell.layer.shadowOffset = CGSize(width: 0, height: 8)
                    cell.layer.zPosition = 100
                } else {
                    cell.contentView.transform = .identity
                    cell.contentView.layer.borderWidth = 0
                    cell.contentView.layer.borderColor = nil
                    cell.layer.shadowOpacity = 0
                    cell.layer.shadowRadius = 0
                    cell.layer.shadowOffset = .zero
                    cell.layer.zPosition = 0
                }
            }
        }

        // MARK: - UICollectionViewDataSource

        func numberOfSections(in collectionView: UICollectionView) -> Int {
            2
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            section == 0 ? 1 : items.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            if indexPath.section == 0 {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.headerReuseID, for: indexPath)
                cell.backgroundColor = .clear
                cell.contentView.backgroundColor = .clear
                cell.contentConfiguration = UIHostingConfiguration {
                    parent.header
                }
                .margins(.all, 0)
                return cell
            }

            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.cardReuseID, for: indexPath)
            let instance = items[indexPath.item]
            cell.isAccessibilityElement = false
            cell.accessibilityIdentifier = "server-card-\(indexPath.item)"
            cell.backgroundColor = .clear
            cell.contentView.backgroundColor = .clear
            cell.contentView.layer.cornerRadius = ServerCardView.cornerRadius
            cell.contentView.layer.cornerCurve = .continuous
            cell.contentView.layer.masksToBounds = true
            cell.contentView.layer.borderWidth = 0
            cell.layer.shadowOpacity = 0

            if parent.isCompactReorderMode {
                let name = parent.displayName(instance)
                let flag = parent.countryCode(instance).map(CountryCatalog.flag(for:)) ?? ""
                cell.contentConfiguration = UIHostingConfiguration {
                    CompactReorderCardView(
                        instance: instance,
                        displayName: name,
                        flag: flag
                    )
                }
                .margins(.all, 0)
            } else {
                let name = parent.displayName(instance)
                let code = parent.countryCode(instance)
                let resetTime = parent.effectiveResetTime(instance)
                cell.contentConfiguration = UIHostingConfiguration {
                    ServerCardView(
                        instance: instance,
                        displayName: name,
                        countryCode: code,
                        effectiveResetTime: resetTime
                    )
                }
                .margins(.all, 0)
            }
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath) -> Bool {
            parent.allowsReordering && indexPath.section == 1
        }

        func collectionView(
            _ collectionView: UICollectionView,
            targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
            atCurrentIndexPath currentIndexPath: IndexPath,
            toProposedIndexPath proposedIndexPath: IndexPath
        ) -> IndexPath {
            let clamped: IndexPath
            if proposedIndexPath.section != 1 {
                clamped = IndexPath(item: proposedIndexPath.section < 1 ? 0 : max(0, items.count - 1), section: 1)
            } else {
                clamped = proposedIndexPath
            }
            if lastProposedIndexPath != clamped {
                lastProposedIndexPath = clamped
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
            }
            return clamped
        }

        func collectionView(
            _ collectionView: UICollectionView,
            moveItemAt sourceIndexPath: IndexPath,
            to destinationIndexPath: IndexPath
        ) {
            guard sourceIndexPath.section == 1, destinationIndexPath.section == 1,
                  sourceIndexPath.item != destinationIndexPath.item,
                  sourceIndexPath.item < items.count,
                  destinationIndexPath.item < items.count else {
                return
            }
            let moved = items.remove(at: sourceIndexPath.item)
            items.insert(moved, at: destinationIndexPath.item)
            let updated = items
            lastItemsSignature = computeItemsSignature(for: updated, parent: parent)
            parent.onCommitOrder(updated)
        }

        // MARK: - UICollectionViewDelegate

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            guard !parent.isCompactReorderMode, indexPath.section == 1, indexPath.item < items.count else { return }
            parent.onSelect(items[indexPath.item])
        }

        func collectionView(_ collectionView: UICollectionView, didHighlightItemAt indexPath: IndexPath) {
            guard !parent.isCompactReorderMode, !isDragging, indexPath.section == 1,
                  let cell = collectionView.cellForItem(at: indexPath) else { return }
            UIView.animate(withDuration: 0.10) {
                cell.contentView.alpha = 0.88
            }
        }

        func collectionView(_ collectionView: UICollectionView, didUnhighlightItemAt indexPath: IndexPath) {
            guard indexPath.section == 1,
                  let cell = collectionView.cellForItem(at: indexPath) else { return }
            UIView.animate(withDuration: 0.14) {
                cell.contentView.alpha = 1.0
            }
        }
    }
}

private struct CompactReorderCardView: View {
    let instance: MonitoredInstance
    let displayName: String
    let flag: String

    private var server: InstanceObservation { instance.observation }

    var body: some View {
        let percent = server.trafficPercent
        let isUnlimited = server.quota["traffic_unlimited"]?.bool == true
        HStack(spacing: 10) {
            if !flag.isEmpty {
                Text(flag)
                    .font(.title3)
                    .frame(width: 26)
            }
            Circle()
                .fill(server.normalizedState.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(server.providerDisplayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    TrafficProgressBar(
                        progress: isUnlimited ? 1 : (percent ?? 0) / 100,
                        color: isUnlimited ? .blue : VPSFormat.trafficColor(percent: percent),
                        height: 4
                    )
                    Text(isUnlimited ? "无限" : VPSFormat.percent(percent))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 38, alignment: .trailing)
                }
            }
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 44)
        }
        .padding(.horizontal, 13)
        .frame(height: 66)
        .frame(maxWidth: .infinity)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: ServerCardView.cornerRadius, style: .continuous)
        )
    }
}
