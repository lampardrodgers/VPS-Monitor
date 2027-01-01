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
    @State private var selectedInstance: MonitoredInstance?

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

    private var canReorderOnMainScreen: Bool {
        sortOption == .custom &&
            selectedProviderFilter == nil &&
            statusFilter == .all &&
            searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if !store.hasConfiguredService && store.instances.isEmpty {
                    onboardingEmptyState
                } else if isReordering {
                    ReorderableServerCollectionView(
                        items: store.sortedInstances(store.instances, by: .custom),
                        headerSignature: "reorder-\(store.instances.count)",
                        isCompactReorderMode: true,
                        allowsReordering: true,
                        displayName: { store.displayName(for: $0) },
                        countryCode: { store.effectiveCountryCode(for: $0) },
                        effectiveResetTime: { store.effectiveResetTime(for: $0) },
                        header: {
                            Text("长按卡片或直接按住右侧 ≡ 手柄，即可上下丝滑拖动排序")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 2)
                        },
                        onSelect: { _ in },
                        onRefresh: { },
                        onCommitOrder: { ordered in
                            store.commitInstanceOrder(ordered)
                        }
                    )
                    .ignoresSafeArea(.container, edges: .bottom)
                } else {
                    let prov = store.providersSummary
                    let traffic = store.trafficSummary
                    let isFilteredEmpty = filteredInstances.isEmpty && !store.instances.isEmpty
                    let headerSig = "\(store.onlineCount)/\(store.totalCount)|\(prov.ok)/\(prov.total)|\(traffic.used)/\(traffic.total)|\(statusFilter.rawValue)|\(selectedProviderFilter ?? "")|\(store.connectionBanner ?? "")|\(store.liveRefreshError ?? "")|\(isFilteredEmpty)"
                    ReorderableServerCollectionView(
                        items: filteredInstances,
                        headerSignature: headerSig,
                        isCompactReorderMode: false,
                        allowsReordering: canReorderOnMainScreen,
                        displayName: { store.displayName(for: $0) },
                        countryCode: { store.effectiveCountryCode(for: $0) },
                        effectiveResetTime: { store.effectiveResetTime(for: $0) },
                        header: {
                            VStack(spacing: 10) {
                                InlineSearchBar(text: $searchText, prompt: "搜索名称、供应商或区域")
                                summaryStrip
                                filterStrip
                                if let banner = store.connectionBanner {
                                    bannerRow(title: "服务连接异常", detail: banner, color: .orange)
                                }
                                if let liveError = store.liveRefreshError {
                                    bannerRow(title: "阿里云实时查询失败", detail: liveError, color: .orange)
                                }
                                if isFilteredEmpty {
                                    VStack(spacing: 8) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.title2)
                                            .foregroundStyle(.secondary)
                                        Text("没有匹配的 VPS")
                                            .font(.headline)
                                        Text("请调整搜索词或清除筛选条件。")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 36)
                                }
                            }
                        },
                        onSelect: { instance in
                            selectedInstance = instance
                        },
                        onRefresh: {
                            await store.refreshAll()
                        },
                        onCommitOrder: { ordered in
                            store.commitInstanceOrder(ordered)
                        }
                    )
                    .ignoresSafeArea(.container, edges: .bottom)
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(isReordering ? "拖动排序" : "VPS Monitor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(item: $selectedInstance) { instance in
                ServerDetailView(instance: instance, store: store)
            }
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

private struct InlineSearchBar: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.search)
                .accessibilityIdentifier("serverSearchField")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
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
            server.quotaNumber("traffic_total_bytes") == nil ? (server.quotaNumber("traffic_used_bytes") != nil || server.quota["traffic_unlimited"]?.bool == true || effectiveResetTime != nil) : true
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
