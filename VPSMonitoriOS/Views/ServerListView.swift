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
        case attention = "需关注"
        var id: String { rawValue }
    }

    private var filteredInstances: [MonitoredInstance] {
        let sorted = store.sortedInstances(store.instances, by: sortOption)
        return sorted.filter { instance in
            if let providerFilter = selectedProviderFilter,
               instance.observation.provider != providerFilter {
                return false
            }
            guard matches(instance, statusFilter) else { return false }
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

    private func matches(_ instance: MonitoredInstance, _ filter: StatusFilter) -> Bool {
        let server = instance.observation
        return switch filter {
        case .all: true
        case .online: server.normalizedState == .online
        case .attention:
            server.normalizedState != .online || server.isStale || (server.trafficPercent ?? 0) >= 80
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
                    .ignoresSafeArea(.container, edges: .vertical)
                } else {
                    let prov = store.providersSummary
                    let traffic = store.trafficSummary
                    let isFilteredEmpty = filteredInstances.isEmpty && !store.instances.isEmpty
                    let counts = StatusFilter.allCases.map { "\(filterCount($0))" }.joined(separator: ",")
                    let headerSig = [
                        "\(store.onlineCount)/\(store.totalCount)", "\(prov.ok)/\(prov.total)",
                        "\(traffic.used)/\(traffic.total)/\(traffic.unlimited)", counts, statusFilter.rawValue,
                        selectedProviderFilter ?? "", store.connectionBanner ?? "", store.liveRefreshError ?? "",
                        "\(isFilteredEmpty)", "\(searchText.isEmpty)", "\(store.lastRefreshAt?.timeIntervalSince1970 ?? 0)"
                    ].joined(separator: "|")
                    ReorderableServerCollectionView(
                        items: filteredInstances,
                        headerSignature: headerSig,
                        isCompactReorderMode: false,
                        allowsReordering: canReorderOnMainScreen,
                        displayName: { store.displayName(for: $0) },
                        countryCode: { store.effectiveCountryCode(for: $0) },
                        effectiveResetTime: { store.effectiveResetTime(for: $0) },
                        header: {
                            VStack(spacing: 12) {
                                overviewCard
                                InlineSearchBar(text: $searchText, prompt: "搜索名称、供应商或区域")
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
                    .ignoresSafeArea(.container, edges: .vertical)
                }
            }
            .background { pageBackground }
            .navigationTitle(isReordering ? "拖动排序" : "VPS Monitor")
            .toolbarTitleDisplayMode(isReordering ? .inline : .inlineLarge)
            .navigationDestination(item: $selectedInstance) { instance in
                ServerDetailView(instance: instance, store: store)
            }
            .toolbar {
                if isReordering {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { setReordering(false) }
                    }
                } else {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            if store.isRefreshing {
                                ProgressView()
                            } else {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(store.isRefreshing || !store.hasConfiguredService)

                        Menu {
                            Picker("排序方式", selection: $sortOption) {
                                ForEach(ServerSortOption.allCases) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            if !store.instances.isEmpty {
                                Button {
                                    sortOption = .custom
                                    setReordering(true)
                                } label: {
                                    Label("拖动排序", systemImage: "line.3.horizontal")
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
                            Label("更多", systemImage: "ellipsis")
                        }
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

    private func setReordering(_ value: Bool) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            isReordering = value
        }
    }

    private func filterCount(_ filter: StatusFilter) -> Int {
        store.instances.count(where: { matches($0, filter) })
    }

    /// A soft tint that starts behind the status bar and fades into the list.
    private var pageBackground: some View {
        Color(.systemGroupedBackground)
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.blue.opacity(0.20), Color.blue.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 420)
            }
            .ignoresSafeArea()
    }

    private var overviewCard: some View {
        let prov = store.providersSummary
        let traffic = store.trafficSummary
        let percent = traffic.total > 0 ? traffic.used / traffic.total * 100 : nil
        let allOnline = store.onlineCount == store.totalCount
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本期流量")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(VPSFormat.bytes(traffic.used))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        if traffic.total > 0 {
                            Text("/ \(VPSFormat.bytes(traffic.total))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 8)
                if let percent {
                    Text(VPSFormat.percent(percent))
                        .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(VPSFormat.trafficColor(percent: percent))
                }
            }

            if let percent {
                TrafficProgressBar(
                    progress: percent / 100,
                    color: VPSFormat.trafficColor(percent: percent),
                    height: 8
                )
            }

            HStack(spacing: 14) {
                statusItem("\(store.onlineCount)/\(store.totalCount) 在线", color: allOnline ? .green : .orange)
                if prov.total > 0 {
                    statusItem("\(prov.ok)/\(prov.total) 供应商正常", color: prov.ok == prov.total ? .green : .orange)
                }
                Spacer(minLength: 0)
                if let lastRefreshAt = store.lastRefreshAt {
                    Text("\(lastRefreshAt.formatted(date: .omitted, time: .shortened)) 更新")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.footnote.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(16)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private func statusItem(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).fontWeight(.medium)
        }
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StatusFilter.allCases) { item in
                    Button {
                        statusFilter = item
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                            Text("\(filterCount(item))")
                                .monospacedDigit()
                                .opacity(0.6)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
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
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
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

struct ServerCardView: View {
    static let cornerRadius: CGFloat = 20

    let instance: MonitoredInstance
    let displayName: String
    let countryCode: String?
    let effectiveResetTime: Date?

    private var server: InstanceObservation { instance.observation }
    private var isUnlimited: Bool { server.quota["traffic_unlimited"]?.bool == true }
    private var usedBytes: Double? { server.quotaNumber("traffic_used_bytes") }
    private var totalBytes: Double? { server.quotaNumber("traffic_total_bytes") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                flagBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    subtitle
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                trafficHeadline
            }

            if let progress = server.trafficPercent, !isUnlimited {
                TrafficProgressBar(
                    progress: progress / 100,
                    color: VPSFormat.trafficColor(percent: progress)
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(trafficDescription)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let resetDescription {
                        Text(resetDescription)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.footnote.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if !metrics.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(metrics, id: \.title) { metric in
                            HStack(spacing: 4) {
                                Text(metric.title).foregroundStyle(.secondary)
                                Text(metric.value).fontWeight(.medium)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.caption.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }
            }
        }
        .padding(16)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        )
    }

    private var flagBadge: some View {
        ZStack {
            Circle().fill(Color(.tertiarySystemGroupedBackground))
            if let countryCode {
                Text(CountryCatalog.flag(for: countryCode)).font(.title3)
            } else {
                Image(systemName: "server.rack")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 40, height: 40)
        .overlay(alignment: .bottomTrailing) {
            Circle()
                .fill(server.normalizedState.color)
                .frame(width: 10, height: 10)
                .padding(2)
                .background(Color(.secondarySystemGroupedBackground), in: Circle())
                .offset(x: 1, y: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(server.normalizedState.label)
    }

    /// Provider and region, plus the state or data age when something is off.
    private var subtitle: Text {
        var parts = [server.providerDisplayName]
        if let region = server.metadataText("region", "location", "datacenter", "node") {
            parts.append(region)
        }
        let base = Text(parts.joined(separator: " · "))
        if server.normalizedState != .online {
            return Text("\(Text(server.normalizedState.label).foregroundStyle(server.normalizedState.color)) · \(base)")
        }
        if server.isStale {
            return Text("\(Text("数据来自 \(VPSFormat.relative(server.observedAt))").foregroundStyle(.orange)) · \(base)")
        }
        return base
    }

    @ViewBuilder
    private var trafficHeadline: some View {
        if isUnlimited {
            Image(systemName: "infinity")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.blue)
                .accessibilityLabel("无限流量")
        } else if let percent = server.trafficPercent {
            Text(VPSFormat.percent(percent))
                .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(percent >= 80 ? VPSFormat.trafficColor(percent: percent) : .primary)
                .fixedSize()
        }
    }

    /// Only metrics the provider really reports, so cards are not filled with dashes.
    private var metrics: [(title: String, value: String)] {
        var result: [(title: String, value: String)] = []
        if let cpu = server.metric("cpu_percent") { result.append(("CPU", VPSFormat.percent(cpu))) }
        if let memory = server.memoryPercent { result.append(("内存", VPSFormat.percent(memory))) }
        if let disk = server.diskPercent { result.append(("磁盘", VPSFormat.percent(disk))) }
        if let down = server.metric("network_in_bps") { result.append(("↓", VPSFormat.bitrate(down))) }
        if let up = server.metric("network_out_bps") { result.append(("↑", VPSFormat.bitrate(up))) }
        return result
    }

    private var trafficDescription: String {
        if isUnlimited { return "无限流量" }
        if let usedBytes, let totalBytes, totalBytes > 0 {
            return "\(VPSFormat.bytes(usedBytes)) / \(VPSFormat.bytes(totalBytes))"
        }
        if let usedBytes { return "已用 \(VPSFormat.bytes(usedBytes))" }
        return "暂无流量数据"
    }

    private var resetDescription: String? {
        guard let effectiveResetTime else { return nil }
        let day = effectiveResetTime.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
        guard effectiveResetTime > .now else { return "\(day) 重置" }
        return "\(VPSFormat.relative(date: effectiveResetTime))重置 · \(day)"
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
