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
        .description("可自由选定要展示的 VPS 节点，在桌面与锁屏实时查看在线状态与流量配额。")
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

    var body: some View {
        VPSWidgetContentView(
            snapshot: entry.snapshot,
            sortMode: entry.sortMode,
            selectedIDs: entry.selectedIDs,
            onlyShowSelected: entry.onlyShowSelected,
            headerTrafficScope: entry.headerTrafficScope,
            isConfigured: entry.isConfigured,
            isOfflineFallback: entry.isOfflineFallback,
            style: layoutStyle
        )
    }

    private var layoutStyle: VPSWidgetContentView.LayoutStyle {
        switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        case .systemLarge: .large
        case .accessoryCircular: .circular
        case .accessoryRectangular: .rectangular
        default: .medium
        }
    }
}
