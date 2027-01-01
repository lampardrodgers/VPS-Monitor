import SwiftUI
import UIKit
import VPSMonitorCore

struct ServerListView: View {
    @ObservedObject var store: IOSMonitorStore
    @Binding var selectedProviderFilter: String?

    @State private var searchText = ""
    @State private var sortOption: ServerSortOption = .custom
    @State private var statusFilter: StatusFilter = .all
    @State private var isShowingAddSource = false
    @State private var isReordering = false

    private enum StatusFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case online = "在线"
        case attention = "异常/告警"
        var id: String { rawValue }
    }

    private var filteredInstances: [MonitoredInstance] {
        let sorted = store.sortedInstances(store.instances, by: sortOption)
        return sorted.filter { instance in
            if let providerFilter = selectedProviderFilter,
               instance.observation.provider != providerFilter {
                return false
            }
            switch statusFilter {
            case .all:
                break
            case .online:
                if instance.observation.normalizedState != .online { return false }
            case .attention:
                let pct = instance.observation.trafficPercent ?? 0
                let isIssue = instance.observation.normalizedState != .online ||
                    instance.observation.isStale ||
                    pct >= 80
                if !isIssue { return false }
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return true }
            let fields = [
                store.displayName(for: instance),
                instance.observation.displayName,
                instance.observation.providerDisplayName,
                instance.observation.provider,
                instance.observation.instanceKey,
                instance.observation.metadataText("region", "location", "datacenter", "node") ?? ""
            ]
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !store.hasConfiguredService && store.instances.isEmpty {
                    onboardingEmptyState
                } else if isReordering {
                    SmoothReorderListView(store: store)
                } else {
                    serverListContent
                }
            }
            .navigationTitle(isReordering ? "拖动排序" : "VPS Monitor")
            .modifier(ConditionalSearchable(isEnabled: !isReordering, text: $searchText))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.instances.isEmpty {
                        Button(isReordering ? "完成" : "排序") {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                if !isReordering {
                                    sortOption = .custom
                                }
                                isReordering.toggle()
                            }
                        }
                        .fontWeight(isReordering ? .semibold : .regular)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !isReordering {
                        Menu {
                            Picker("排序方式", selection: $sortOption) {
                                ForEach(ServerSortOption.allCases) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            Divider()
                            Button {
                                Task { await store.refreshAliyunLive() }
                            } label: {
                                Label("刷新阿里云实时流量", systemImage: "bolt.horizontal")
                            }
                            .disabled(store.isRefreshingAliyun || !store.hasConfiguredService)

                            Button {
                                isShowingAddSource = true
                            } label: {
                                Label("添加监控服务", systemImage: "plus.circle")
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down.circle")
                        }

                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            if store.isRefreshing {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .disabled(store.isRefreshing || !store.hasConfiguredService)
                    }
                }
            }
            .sheet(isPresented: $isShowingAddSource) {
                SourceEditorSheet(store: store, existing: nil)
            }
        }
    }

    private var onboardingEmptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "server.rack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.tint)
            VStack(spacing: 8) {
                Text("连接你的 VPS Monitor 服务")
                    .font(.title3.weight(.semibold))
                Text("输入已部署的 HTTPS 监控 API 地址与只读 Bearer Token，即可在 iPhone 和桌面小组件实时查看所有 VPS 状态与流量。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Button {
                isShowingAddSource = true
            } label: {
                Label("添加监控服务", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: 240)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .padding()
    }

    private var serverListContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                summaryStrip
                filterStrip

                if let banner = store.connectionBanner {
                    bannerRow(title: "服务连接异常", detail: banner, color: .orange)
                }

                if let liveError = store.liveRefreshError {
                    bannerRow(title: "阿里云实时查询失败", detail: liveError, color: .orange)
                }

                if filteredInstances.isEmpty {
                    ContentUnavailableView(
                        "没有匹配的 VPS",
                        systemImage: "magnifyingglass",
                        description: Text("请调整搜索词或清除筛选条件。")
                    )
                    .padding(.top, 40)
                } else {
                    ForEach(filteredInstances) { instance in
                        NavigationLink {
                            ServerDetailView(instance: instance, store: store)
                        } label: {
                            ServerCardView(
                                instance: instance,
                                displayName: store.displayName(for: instance),
                                countryCode: store.effectiveCountryCode(for: instance),
                                effectiveResetTime: store.effectiveResetTime(for: instance)
                            )
                        }
                        .buttonStyle(CardPressButtonStyle())
                    }
                }

                if let lastRefreshAt = store.lastRefreshAt {
                    Text("上次更新：\(VPSFormat.relative(date: lastRefreshAt))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                        .padding(.bottom, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await store.refreshAll()
        }
    }

    private var summaryStrip: some View {
        let prov = store.providersSummary
        let traffic = store.trafficSummary
        return HStack(spacing: 10) {
            SummaryChip(
                title: "在线",
                value: "\(store.onlineCount) / \(store.totalCount)",
                symbol: "checkmark.circle.fill",
                tint: store.onlineCount == store.totalCount ? .green : .orange
            )
            SummaryChip(
                title: "供应商",
                value: "\(prov.ok) / \(prov.total)",
                symbol: "building.2.fill",
                tint: prov.ok == prov.total ? .blue : .orange
            )
            SummaryChip(
                title: "总流量",
                value: traffic.total > 0
                    ? "\(VPSFormat.bytes(traffic.used)) / \(VPSFormat.bytes(traffic.total))"
                    : VPSFormat.bytes(traffic.used),
                symbol: "arrow.up.arrow.down",
                tint: .indigo
            )
        }
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StatusFilter.allCases) { item in
                    Button {
                        statusFilter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                statusFilter == item ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(statusFilter == item ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                if let provider = selectedProviderFilter {
                    Button {
                        selectedProviderFilter = nil
                    } label: {
                        HStack(spacing: 4) {
                            Text("供应商：\(provider)")
                            Image(systemName: "xmark.circle.fill")
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                        .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func bannerRow(title: String, detail: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(color)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Silky Vertical Drag-to-Reorder List (Rounded Highlighted Card, Live Spring Swaps, Haptics)

private struct SmoothReorderListView: View {
    @ObservedObject var store: IOSMonitorStore

    @State private var items: [MonitoredInstance] = []
    @State private var draggingID: String?
    @State private var rawTranslationY: CGFloat = 0
    @State private var accumulatedSwapOffset: CGFloat = 0

    private let rowHeight: CGFloat = 64
    private let rowSpacing: CGFloat = 10
    private var rowPitch: CGFloat { rowHeight + rowSpacing }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: rowSpacing) {
                    Text("按住右侧 ≡ 手柄（或长按卡片）上下拖动即可实时调整顺序")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 2)

                    ForEach(items) { instance in
                        let isDragging = draggingID == instance.id
                        let visualOffsetY = isDragging ? (rawTranslationY - accumulatedSwapOffset) : 0

                        reorderCard(instance: instance, isDragging: isDragging, proxy: proxy)
                            .frame(height: rowHeight)
                            .scaleEffect(isDragging ? 1.03 : 1.0)
                            .offset(y: visualOffsetY)
                            .zIndex(isDragging ? 100 : 0)
                            .animation(.spring(response: 0.25, dampingFraction: 0.84), value: isDragging)
                            .id(instance.id)
                    }
                }
                .coordinateSpace(name: "reorderContainer")
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDisabled(draggingID != nil)
            .background(Color(.systemGroupedBackground))
        }
        .onAppear {
            items = store.sortedInstances(store.instances, by: .custom)
        }
    }

    private func reorderCard(
        instance: MonitoredInstance,
        isDragging: Bool,
        proxy: ScrollViewProxy
    ) -> some View {
        let server = instance.observation
        let flag = store.effectiveCountryCode(for: instance).map(CountryCatalog.flag(for:)) ?? ""
        let percent = server.trafficPercent

        return HStack(spacing: 10) {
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
                    Text(store.displayName(for: instance))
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
                        progress: server.quota["traffic_unlimited"]?.bool == true ? 1 : (percent ?? 0) / 100,
                        color: server.quota["traffic_unlimited"]?.bool == true ? .blue : VPSFormat.trafficColor(percent: percent),
                        height: 4
                    )
                    Text(server.quota["traffic_unlimited"]?.bool == true ? "无限" : VPSFormat.percent(percent))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 38, alignment: .trailing)
                }
            }

            // Generous right-side drag grip hit target for instant 0ms vertical drag
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isDragging ? Color.accentColor : Color.secondary.opacity(0.75))
                .frame(width: 48, height: rowHeight)
                .contentShape(Rectangle())
                .highPriorityGesture(immediateDragGesture(for: instance.id, proxy: proxy))
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDragging
                      ? Color(.secondarySystemGroupedBackground)
                      : Color(.secondarySystemGroupedBackground))
                .overlay {
                    if isDragging {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                    }
                }
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isDragging ? Color.accentColor : Color.primary.opacity(0.06),
                    lineWidth: isDragging ? 2 : 1
                )
        }
        .shadow(
            color: isDragging ? Color.accentColor.opacity(0.24) : Color.black.opacity(0.04),
            radius: isDragging ? 14 : 2,
            y: isDragging ? 6 : 1
        )
        .gesture(longPressThenDragGesture(for: instance.id, proxy: proxy))
    }

    private func immediateDragGesture(for id: String, proxy: ScrollViewProxy) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("reorderContainer"))
            .onChanged { value in
                handleDragChanged(id: id, translationY: value.translation.height, proxy: proxy)
            }
            .onEnded { _ in
                handleDragEnded()
            }
    }

    private func longPressThenDragGesture(for id: String, proxy: ScrollViewProxy) -> some Gesture {
        LongPressGesture(minimumDuration: 0.18)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("reorderContainer")))
            .onChanged { phase in
                switch phase {
                case .first(true):
                    break
                case let .second(true, drag):
                    if draggingID == nil {
                        beginDragging(id: id)
                    }
                    if let drag {
                        handleDragChanged(id: id, translationY: drag.translation.height, proxy: proxy)
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                handleDragEnded()
            }
    }

    private func beginDragging(id: String) {
        draggingID = id
        rawTranslationY = 0
        accumulatedSwapOffset = 0
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func handleDragChanged(id: String, translationY: CGFloat, proxy: ScrollViewProxy) {
        if draggingID == nil {
            beginDragging(id: id)
        }
        guard draggingID == id,
              var currentIndex = items.firstIndex(where: { $0.id == id }) else {
            return
        }

        rawTranslationY = translationY
        var effectiveOffset = rawTranslationY - accumulatedSwapOffset

        while effectiveOffset > rowPitch * 0.5, currentIndex < items.count - 1 {
            let nextIndex = currentIndex + 1
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                items.swapAt(currentIndex, nextIndex)
            }
            currentIndex = nextIndex
            accumulatedSwapOffset += rowPitch
            effectiveOffset = rawTranslationY - accumulatedSwapOffset
            UISelectionFeedbackGenerator().selectionChanged()
            if currentIndex + 1 < items.count {
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(items[min(items.count - 1, currentIndex + 1)].id, anchor: .bottom)
                }
            }
        }

        while effectiveOffset < -rowPitch * 0.5, currentIndex > 0 {
            let prevIndex = currentIndex - 1
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                items.swapAt(currentIndex, prevIndex)
            }
            currentIndex = prevIndex
            accumulatedSwapOffset -= rowPitch
            effectiveOffset = rawTranslationY - accumulatedSwapOffset
            UISelectionFeedbackGenerator().selectionChanged()
            if currentIndex > 0 {
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(items[max(0, currentIndex - 1)].id, anchor: .top)
                }
            }
        }
    }

    private func handleDragEnded() {
        guard draggingID != nil else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
            draggingID = nil
            rawTranslationY = 0
            accumulatedSwapOffset = 0
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.commitInstanceOrder(items)
    }
}

private struct ConditionalSearchable: ViewModifier {
    let isEnabled: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isEnabled {
            content.searchable(text: $text, prompt: "搜索名称、供应商或区域")
        } else {
            content
        }
    }
}

private struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct SummaryChip: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption2)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ServerCardView: View {
    let instance: MonitoredInstance
    let displayName: String
    let countryCode: String?
    let effectiveResetTime: Date?

    private var server: InstanceObservation { instance.observation }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                if let code = countryCode {
                    Text(CountryCatalog.flag(for: code))
                        .font(.title2)
                        .frame(width: 30)
                }
                Circle()
                    .fill(server.normalizedState.color)
                    .frame(width: 9, height: 9)
                    .overlay {
                        if server.normalizedState == .online {
                            Circle().stroke(server.normalizedState.color.opacity(0.25), lineWidth: 4)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(server.providerDisplayName)
                        if let region = server.metadataText("region", "location", "datacenter", "node") {
                            Text("· \(region)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer()

                if server.isStale {
                    Text("陈旧")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 12) {
                metricLabel("CPU", VPSFormat.percent(server.metric("cpu_percent")))
                metricLabel("内存", VPSFormat.percent(server.memoryPercent))
                metricLabel("磁盘", VPSFormat.percent(server.diskPercent))
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down")
                    Text(VPSFormat.bitrate(server.metric("network_in_bps")))
                    Image(systemName: "arrow.up")
                    Text(VPSFormat.bitrate(server.metric("network_out_bps")))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            if hasTrafficData {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(trafficDescription)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text(resetDescription)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    if let progress = trafficProgress {
                        TrafficProgressBar(progress: progress, color: trafficColor)
                    }
                }
            }
        }
        .padding(13)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func metricLabel(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.caption)
        .lineLimit(1)
    }

    private var trafficProgress: Double? {
        if let percent = server.trafficPercent { return percent / 100 }
        if server.quotaNumber("traffic_used_bytes") != nil,
           server.quotaNumber("traffic_total_bytes") == nil {
            return 1
        }
        return nil
    }

    private var trafficColor: Color {
        if server.quotaNumber("traffic_used_bytes") != nil,
           server.quotaNumber("traffic_total_bytes") == nil {
            return .blue
        }
        return VPSFormat.trafficColor(percent: server.trafficPercent)
    }

    private var hasTrafficData: Bool {
        server.quota["traffic_unlimited"]?.bool == true ||
            server.quotaNumber("traffic_used_bytes") != nil ||
            server.quotaNumber("traffic_total_bytes") != nil ||
            effectiveResetTime != nil
    }

    private var trafficDescription: String {
        if server.quota["traffic_unlimited"]?.bool == true {
            return "无限流量 / 带宽型"
        }
        let used = server.quotaNumber("traffic_used_bytes")
        let total = server.quotaNumber("traffic_total_bytes")
        if let used, let total, total > 0 {
            return "已用 \(VPSFormat.bytes(used)) / \(VPSFormat.bytes(total)) · \(VPSFormat.percent(server.trafficPercent))"
        }
        if let used {
            return "已用 \(VPSFormat.bytes(used)) / 总额未提供"
        }
        return "流量数据未提供"
    }

    private var resetDescription: String {
        guard let effectiveResetTime else { return "重置 —" }
        return "重置 \(effectiveResetTime.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()))"
    }
}

struct TrafficProgressBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(color)
                    .frame(width: max(5, proxy.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: height)
    }
}
