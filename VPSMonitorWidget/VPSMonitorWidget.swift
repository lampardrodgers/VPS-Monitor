import SwiftUI
import VPSMonitorCore
import WidgetKit

@main
struct VPSMonitorWidgetBundle: WidgetBundle {
    var body: some Widget {
        VPSMonitorStatusWidget()
    }
}

struct VPSMonitorStatusWidget: Widget {
    let kind: String = "VPSMonitorStatusWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: VPSWidgetConfigurationIntent.self,
            provider: VPSWidgetTimelineProvider()
        ) { entry in
            VPSMonitorWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("VPS 流量监控")
        .description("在桌面与锁屏实时查看 VPS 在线状态与流量配额。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

struct VPSMonitorWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VPSWidgetEntry

    private var orderedItems: [WidgetInstanceItem] {
        entry.snapshot.sortedItems(mode: entry.sortMode, pinnedID: entry.pinnedID)
    }

    var body: some View {
        if !entry.isConfigured {
            unconfiguredView
        } else {
            switch family {
            case .systemSmall:
                smallWidget
            case .systemMedium:
                mediumWidget
            case .systemLarge:
                largeWidget
            case .accessoryCircular:
                lockScreenCircular
            case .accessoryRectangular:
                lockScreenRectangular
            default:
                mediumWidget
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

    // MARK: - Small Widget

    private var smallWidget: some View {
        let top = orderedItems.first
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Circle()
                        .fill(entry.snapshot.instancesOnline == entry.snapshot.instancesTotal ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text("\(entry.snapshot.instancesOnline)/\(entry.snapshot.instancesTotal)")
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                Spacer()
                Text(entry.isOfflineFallback ? "缓存" : "VPS")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("总流量")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(VPSFormat.bytes(entry.snapshot.trafficUsedBytes))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                if entry.snapshot.trafficTotalBytes > 0 {
                    Text("/ \(VPSFormat.bytes(entry.snapshot.trafficTotalBytes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if let top {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 3) {
                        if !top.flag.isEmpty {
                            Text(top.flag).font(.caption2)
                        }
                        Text(top.displayName)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(top.trafficUnlimited ? "∞" : VPSFormat.percent(top.trafficPercent))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(VPSFormat.trafficColor(percent: top.trafficPercent))
                    }
                    WidgetProgressBar(
                        progress: (top.trafficPercent ?? 0) / 100,
                        color: VPSFormat.trafficColor(percent: top.trafficPercent)
                    )
                }
            }
        }
    }

    // MARK: - Medium Widget

    private var mediumWidget: some View {
        VStack(alignment: .leading, spacing: 7) {
            widgetHeader
            VStack(spacing: 6) {
                ForEach(Array(orderedItems.prefix(3))) { item in
                    compactRow(item, showQuotaText: false)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Large Widget

    private var largeWidget: some View {
        VStack(alignment: .leading, spacing: 9) {
            widgetHeader
            Divider()
            VStack(spacing: 8) {
                ForEach(Array(orderedItems.prefix(6))) { item in
                    compactRow(item, showQuotaText: true)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text("供应商 \(entry.snapshot.providersOk)/\(entry.snapshot.providersTotal)")
                Spacer()
                Text("更新于 \(entry.snapshot.generatedAt.formatted(date: .omitted, time: .shortened))")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Lock Screen Widgets

    private var lockScreenCircular: some View {
        let total = max(1, entry.snapshot.instancesTotal)
        let ratio = Double(entry.snapshot.instancesOnline) / Double(total)
        return Gauge(value: ratio) {
            Text("VPS")
        } currentValueLabel: {
            Text("\(entry.snapshot.instancesOnline)")
                .font(.headline.monospacedDigit())
        }
        .gaugeStyle(.accessoryCircular)
    }

    private var lockScreenRectangular: some View {
        let top = orderedItems.first
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("VPS \(entry.snapshot.instancesOnline)/\(entry.snapshot.instancesTotal)")
                    .font(.caption.weight(.bold).monospacedDigit())
                Spacer()
                if let top {
                    Text(top.trafficUnlimited ? "∞" : VPSFormat.percent(top.trafficPercent))
                        .font(.caption.monospacedDigit())
                }
            }
            if let top {
                Text(top.displayName)
                    .font(.caption2)
                    .lineLimit(1)
                Gauge(value: min(1, max(0, (top.trafficPercent ?? 0) / 100))) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryLinearCapacity)
            }
        }
    }

    // MARK: - Reusable Subviews

    private var widgetHeader: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(entry.snapshot.instancesOnline == entry.snapshot.instancesTotal ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text("在线 \(entry.snapshot.instancesOnline)/\(entry.snapshot.instancesTotal)")
                .font(.caption.weight(.semibold).monospacedDigit())
            Spacer()
            Text(
                entry.snapshot.trafficTotalBytes > 0
                    ? "\(VPSFormat.bytes(entry.snapshot.trafficUsedBytes)) / \(VPSFormat.bytes(entry.snapshot.trafficTotalBytes))"
                    : VPSFormat.bytes(entry.snapshot.trafficUsedBytes)
            )
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func compactRow(_ item: WidgetInstanceItem, showQuotaText: Bool) -> some View {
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
                Spacer(minLength: 4)
                if showQuotaText, let used = item.trafficUsedBytes, let total = item.trafficTotalBytes, total > 0 {
                    Text("\(VPSFormat.bytes(used))/\(VPSFormat.bytes(total))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.trafficUnlimited ? "无限" : VPSFormat.percent(item.trafficPercent))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent))
                    .frame(minWidth: 38, alignment: .trailing)
            }
            WidgetProgressBar(
                progress: item.trafficUnlimited ? 1 : (item.trafficPercent ?? 0) / 100,
                color: item.trafficUnlimited ? .blue : VPSFormat.trafficColor(percent: item.trafficPercent)
            )
        }
    }
}

private struct WidgetProgressBar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, proxy.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: 4)
    }
}
