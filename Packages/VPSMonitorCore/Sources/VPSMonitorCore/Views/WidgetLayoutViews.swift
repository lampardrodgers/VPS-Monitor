import SwiftUI

public struct VPSWidgetContentView: View {
    public enum LayoutStyle: String, CaseIterable, Identifiable, Sendable {
        case small
        case medium
        case large
        case circular
        case rectangular

        public var id: String { rawValue }
    }

    public let snapshot: WidgetSnapshot
    public let sortMode: WidgetSortMode
    public let selectedIDs: [String]
    public let onlyShowSelected: Bool
    public let headerTrafficScope: WidgetHeaderTrafficScope
    public let isConfigured: Bool
    public let isOfflineFallback: Bool
    public let style: LayoutStyle

    public init(
        snapshot: WidgetSnapshot,
        sortMode: WidgetSortMode,
        selectedIDs: [String] = [],
        onlyShowSelected: Bool = false,
        headerTrafficScope: WidgetHeaderTrafficScope = .allVPS,
        isConfigured: Bool = true,
        isOfflineFallback: Bool = false,
        style: LayoutStyle
    ) {
        self.snapshot = snapshot
        self.sortMode = sortMode
        self.selectedIDs = selectedIDs
        self.onlyShowSelected = onlyShowSelected
        self.headerTrafficScope = headerTrafficScope
        self.isConfigured = isConfigured
        self.isOfflineFallback = isOfflineFallback
        self.style = style
    }

    private var orderedItems: [WidgetInstanceItem] {
        snapshot.sortedItems(
            mode: sortMode,
            selectedIDs: selectedIDs,
            onlyShowSelected: onlyShowSelected
        )
    }

    public var body: some View {
        if !isConfigured {
            unconfiguredView
        } else {
            switch style {
            case .small:
                smallWidget
            case .medium:
                mediumWidget
            case .large:
                largeWidget
            case .circular:
                lockScreenCircular
            case .rectangular:
                lockScreenRectangular
            }
        }
    }

    private var unconfiguredView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "server.rack")
                .font(.title3)
                .foregroundStyle(.tint)
            Text("VPS Monitor")
                .font(.headline)
            Text("打开 App 添加监控服务后即可显示实时数据。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Small Widget (Top Header with Used/Total + 3 Compact VPS Rows, or Single Focus)

    private var smallWidget: some View {
        let items = Array(orderedItems.prefix(3))
        let isSingleFocus = onlyShowSelected && items.count == 1
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Circle()
                    .fill(snapshot.instancesOnline == snapshot.instancesTotal ? Color.green : Color.orange)
                    .frame(width: 6.5, height: 6.5)
                Text("\(snapshot.instancesOnline)/\(snapshot.instancesTotal)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                Spacer(minLength: 3)
                Text(isOfflineFallback ? "缓存" : headerTrafficText(for: items, compact: true))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Divider()
                .padding(.vertical, 4)

            if isSingleFocus, let item = items.first {
                smallSingleFocusView(item)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        smallItemRow(item)
                        if index < items.count - 1 {
                            Spacer(minLength: 3)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func smallSingleFocusView(_ item: WidgetInstanceItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if !item.flag.isEmpty {
                    Text(item.flag).font(.subheadline)
                }
                Text(item.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Text(item.trafficUnlimited ? "无限流量" : VPSFormat.percent(item.trafficPercent))
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent))

            VPSWidgetProgressBar(
                progress: item.trafficUnlimited ? 1 : (item.trafficPercent ?? 0) / 100,
                color: item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent),
                height: 6
            )

            Spacer(minLength: 0)

            Text(quotaShortText(item, compact: false))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let reset = item.trafficResetAt {
                Text("重置 \(reset.formatted(.dateTime.month(.twoDigits).day(.twoDigits)))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func smallItemRow(_ item: WidgetInstanceItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                if !item.flag.isEmpty {
                    Text(item.flag)
                        .font(.system(size: 10.5))
                }
                Text(item.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                Text(item.trafficUnlimited ? "∞" : VPSFormat.percent(item.trafficPercent))
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent))
            }
            VPSWidgetProgressBar(
                progress: item.trafficUnlimited ? 1 : (item.trafficPercent ?? 0) / 100,
                color: item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent),
                height: 3.5
            )
            Text(quotaShortText(item, compact: true))
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - Medium Widget (4 Rows Filling Full Height)

    private var mediumWidget: some View {
        let items = Array(orderedItems.prefix(4))
        return VStack(alignment: .leading, spacing: 0) {
            widgetHeader(for: items)
            Divider()
                .padding(.vertical, 5)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    compactRow(item, showQuotaText: true, showResetDate: false)
                    if index < items.count - 1 {
                        Spacer(minLength: 4)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Large Widget (8 Rows Evenly Distributed + Footer)

    private var largeWidget: some View {
        let items = Array(orderedItems.prefix(8))
        return VStack(alignment: .leading, spacing: 0) {
            widgetHeader(for: items)
            Divider()
                .padding(.vertical, 6)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    compactRow(item, showQuotaText: true, showResetDate: items.count <= 6)
                    if index < items.count - 1 {
                        Spacer(minLength: 5)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            Divider()
                .padding(.top, 6)
                .padding(.bottom, 4)
            HStack {
                Text(onlyShowSelected && !selectedIDs.isEmpty
                     ? "已指定 \(items.count) 台 · 供应商 \(snapshot.providersOk)/\(snapshot.providersTotal)"
                     : "共 \(snapshot.instancesTotal) 台 · 供应商 \(snapshot.providersOk)/\(snapshot.providersTotal)")
                Spacer()
                Text("更新于 \(snapshot.generatedAt.formatted(date: .omitted, time: .shortened))")
            }
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Lock Screen Widgets

    private var lockScreenCircular: some View {
        let total = max(1, snapshot.instancesTotal)
        let ratio = Double(snapshot.instancesOnline) / Double(total)
        return Gauge(value: ratio) {
            Text("VPS")
        } currentValueLabel: {
            Text("\(snapshot.instancesOnline)")
                .font(.headline.monospacedDigit())
        }
        .gaugeStyle(.accessoryCircular)
    }

    private var lockScreenRectangular: some View {
        let top = orderedItems.first
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("VPS \(snapshot.instancesOnline)/\(snapshot.instancesTotal)")
                    .font(.caption.weight(.bold).monospacedDigit())
                Spacer()
                if let top {
                    Text(top.trafficUnlimited ? "∞" : VPSFormat.percent(top.trafficPercent))
                        .font(.caption.monospacedDigit())
                }
            }
            if let top {
                Text("\(top.flag) \(top.displayName)")
                    .font(.caption2)
                    .lineLimit(1)
                Gauge(value: min(1, max(0, (top.trafficPercent ?? 0) / 100))) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryLinearCapacity)
            }
        }
    }

    // MARK: - Subviews

    private func widgetHeader(for displayedItems: [WidgetInstanceItem]) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(snapshot.instancesOnline == snapshot.instancesTotal ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text("在线 \(snapshot.instancesOnline)/\(snapshot.instancesTotal)")
                .font(.caption.weight(.bold).monospacedDigit())
            Spacer()
            Text(headerTrafficText(for: displayedItems, compact: false))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private func headerTrafficText(for displayedItems: [WidgetInstanceItem], compact: Bool) -> String {
        let used: Double
        let total: Double
        switch headerTrafficScope {
        case .allVPS:
            used = snapshot.trafficUsedBytes
            total = snapshot.trafficTotalBytes
        case .displayedVPS:
            used = displayedItems.reduce(0.0) { $0 + ($1.trafficUsedBytes ?? 0) }
            total = displayedItems.reduce(0.0) { $0 + ($1.trafficTotalBytes ?? 0) }
        }
        if compact {
            if total > 0 {
                return "\(VPSFormat.compactBytes(used))/\(VPSFormat.compactBytes(total))"
            }
            return VPSFormat.compactBytes(used)
        } else {
            if total > 0 {
                return "\(VPSFormat.bytes(used)) / \(VPSFormat.bytes(total))"
            }
            return VPSFormat.bytes(used)
        }
    }

    private func compactRow(_ item: WidgetInstanceItem, showQuotaText: Bool, showResetDate: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(item.state.color)
                    .frame(width: 6, height: 6)
                if !item.flag.isEmpty {
                    Text(item.flag).font(.caption2)
                }
                Text(item.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if showQuotaText {
                    Text(quotaShortText(item, compact: false))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if showResetDate, let reset = item.trafficResetAt {
                    Text(reset.formatted(.dateTime.month(.twoDigits).day(.twoDigits)))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Text(item.trafficUnlimited ? "无限" : VPSFormat.percent(item.trafficPercent))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent))
                    .frame(minWidth: 38, alignment: .trailing)
            }
            VPSWidgetProgressBar(
                progress: item.trafficUnlimited ? 1 : (item.trafficPercent ?? 0) / 100,
                color: item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent),
                height: 4.5
            )
        }
    }

    private func quotaShortText(_ item: WidgetInstanceItem, compact: Bool) -> String {
        if item.trafficUnlimited {
            return "无限流量"
        }
        if let used = item.trafficUsedBytes, let total = item.trafficTotalBytes, total > 0 {
            return compact
                ? "\(VPSFormat.compactBytes(used))/\(VPSFormat.compactBytes(total))"
                : "\(VPSFormat.bytes(used))/\(VPSFormat.bytes(total))"
        }
        if let used = item.trafficUsedBytes {
            return compact ? "已用 \(VPSFormat.compactBytes(used))" : "已用 \(VPSFormat.bytes(used))"
        }
        return "暂无流量数据"
    }
}

private struct VPSWidgetProgressBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 4.5

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, proxy.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: height)
    }
}
