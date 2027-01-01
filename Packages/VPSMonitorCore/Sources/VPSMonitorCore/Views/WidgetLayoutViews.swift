import SwiftUI

public struct VPSWidgetContentView: View {
    public enum LayoutStyle: String, CaseIterable, Identifiable, Sendable {
        case small
        case medium
        case large
        case circular
        case rectangular

        public var id: String { rawValue }

        /// Padding between the widget's edge and its content, shared by the real widget and the in-app preview.
        public var contentPadding: CGFloat {
            switch self {
            case .small: 12
            case .medium, .large: 14
            case .circular, .rectangular: 0
            }
        }
    }

    public let snapshot: WidgetSnapshot
    public let preferences: WidgetPreferences
    public let isConfigured: Bool
    public let isOfflineFallback: Bool
    public let style: LayoutStyle

    public init(
        snapshot: WidgetSnapshot,
        preferences: WidgetPreferences,
        isConfigured: Bool = true,
        isOfflineFallback: Bool = false,
        style: LayoutStyle
    ) {
        self.snapshot = snapshot
        self.preferences = preferences
        self.isConfigured = isConfigured
        self.isOfflineFallback = isOfflineFallback
        self.style = style
    }

    private var orderedItems: [WidgetInstanceItem] {
        snapshot.sortedItems(
            mode: preferences.sortMode,
            selectedIDs: preferences.selectedIDs,
            onlyShowSelected: preferences.onlyShowSelected
        )
    }

    public var body: some View {
        if !isConfigured {
            messageView(title: "VPS Monitor", detail: "打开 App 添加监控服务后即可显示实时数据。")
        } else if snapshot.items.isEmpty, style != .circular {
            messageView(title: "暂无数据", detail: "打开 App 刷新一次，这里就会显示你的 VPS。")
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

    private func messageView(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "server.rack")
                .font(.title3)
                .foregroundStyle(.tint)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Small Widget

    private var smallWidget: some View {
        let items = orderedItems
        return VStack(alignment: .leading, spacing: 0) {
            if items.count == 1, let item = items.first {
                smallHeader(for: items)
                Divider().padding(.vertical, 4)
                smallSingleFocusView(item)
            } else {
                adaptiveList(items, size: .small) { visible, _ in
                    smallHeader(for: visible)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func smallHeader(for displayedItems: [WidgetInstanceItem]) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(onlineColor)
                .frame(width: 6.5, height: 6.5)
            Text("\(snapshot.instancesOnline)/\(snapshot.instancesTotal)")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .lineLimit(1)
            Spacer(minLength: 3)
            Text(isOfflineFallback ? "缓存" : headerTrafficText(for: displayedItems, compact: true))
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(height: 14)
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

    // MARK: - Medium & Large Widgets

    private var mediumWidget: some View {
        adaptiveList(orderedItems, size: .medium) { visible, hidden in
            widgetHeader(for: visible, hiddenCount: hidden)
        }
    }

    private var largeWidget: some View {
        let items = orderedItems
        return VStack(alignment: .leading, spacing: 0) {
            adaptiveList(items, size: .large) { visible, hidden in
                widgetHeader(for: visible, hiddenCount: hidden)
            }
            Divider()
                .padding(.top, 6)
                .padding(.bottom, 4)
            HStack {
                Text(items.count < snapshot.items.count
                     ? "已指定 \(items.count) 台 · 供应商 \(snapshot.providersOk)/\(snapshot.providersTotal)"
                     : "共 \(snapshot.instancesTotal) 台 · 供应商 \(snapshot.providersOk)/\(snapshot.providersTotal)")
                Spacer()
                Text("\(isOfflineFallback ? "缓存于" : "更新于") \(snapshot.generatedAt.formatted(date: .omitted, time: .shortened))")
            }
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    // MARK: - Adaptive List

    /// Height of the header line plus the divider under it.
    private static var listTopInset: Double { 23 }

    /// Lays out as many items as the widget's real size allows, in one or two columns.
    private func adaptiveList<Header: View>(
        _ items: [WidgetInstanceItem],
        size: WidgetLayoutPlan.Size,
        @ViewBuilder header: @escaping ([WidgetInstanceItem], Int) -> Header
    ) -> some View {
        GeometryReader { proxy in
            let plan = WidgetLayoutPlan(
                size: size,
                listHeight: proxy.size.height - Self.listTopInset,
                itemCount: items.count
            )
            let visible = Array(items.prefix(plan.visibleCount))
            VStack(alignment: .leading, spacing: 0) {
                header(visible, plan.hiddenCount)
                Divider()
                    .padding(.vertical, 4)
                HStack(alignment: .top, spacing: 14) {
                    ForEach(0..<plan.columns, id: \.self) { column in
                        VStack(spacing: plan.rowSpacing) {
                            ForEach(visible.dropFirst(column * plan.rowsPerColumn).prefix(plan.rowsPerColumn)) { item in
                                row(item, style: plan.rowStyle)
                                    .frame(height: plan.rowStyle.height)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func row(_ item: WidgetInstanceItem, style: WidgetLayoutPlan.RowStyle) -> some View {
        switch style {
        case .regular: regularRow(item)
        case .detailed: narrowRow(item, showQuota: true)
        case .compact: narrowRow(item, showQuota: false)
        }
    }

    private func narrowRow(_ item: WidgetInstanceItem, showQuota: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                leadingMark(item, size: 10.5)
                Text(item.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                percentText(item, size: 10.5)
            }
            .frame(height: 13)
            progressBar(item, height: 3.5)
            if showQuota {
                Text(quotaShortText(item, compact: true))
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func regularRow(_ item: WidgetInstanceItem) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 5) {
                leadingMark(item, size: 11)
                Text(item.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(quotaShortText(item, compact: false))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                percentText(item, size: 11)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .frame(height: 14)
            progressBar(item, height: 4.5)
        }
    }

    /// The flag, plus a colored dot only when the VPS is not online.
    @ViewBuilder
    private func leadingMark(_ item: WidgetInstanceItem, size: CGFloat) -> some View {
        if item.state != .online || item.flag.isEmpty {
            Circle()
                .fill(item.state.color)
                .frame(width: 6, height: 6)
        }
        if !item.flag.isEmpty {
            Text(item.flag).font(.system(size: size))
        }
    }

    private func percentText(_ item: WidgetInstanceItem, size: CGFloat) -> some View {
        Text(item.trafficUnlimited ? "∞" : VPSFormat.percent(item.trafficPercent))
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .foregroundStyle(item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent))
            .lineLimit(1)
            .fixedSize()
    }

    private func progressBar(_ item: WidgetInstanceItem, height: CGFloat) -> some View {
        VPSWidgetProgressBar(
            progress: item.trafficUnlimited ? 1 : (item.trafficPercent ?? 0) / 100,
            color: item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent),
            height: height
        )
    }

    private var onlineColor: Color {
        snapshot.instancesOnline == snapshot.instancesTotal ? .green : .orange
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

    private func widgetHeader(for displayedItems: [WidgetInstanceItem], hiddenCount: Int) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(onlineColor)
                .frame(width: 7, height: 7)
            Text("在线 \(snapshot.instancesOnline)/\(snapshot.instancesTotal)")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
            if hiddenCount > 0 {
                Text("另有 \(hiddenCount) 台")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(headerTrafficText(for: displayedItems, compact: false))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(height: 14)
    }

    private func headerTrafficText(for displayedItems: [WidgetInstanceItem], compact: Bool) -> String {
        let used: Double
        let total: Double
        switch preferences.headerTrafficScope {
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
