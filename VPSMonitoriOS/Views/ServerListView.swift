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
    @State private var isChoosingTraffic = false
    @State private var editMode: EditMode = .inactive
    @State private var isSearching = false
    @AppStorage("serverListStyle") private var displayStyle: DisplayStyle = .card

    private enum DisplayStyle: String, CaseIterable, Identifiable {
        case card
        case compact
        var id: String { rawValue }
        var title: String { self == .card ? "卡片" : "紧凑列表" }
        var icon: String { self == .card ? "rectangle.grid.1x2" : "list.bullet" }
    }

    /// Reordering always uses the short rows, so more of the list is in reach.
    private var showsCards: Bool { displayStyle == .card && !editMode.isEditing }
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

    private var canReorder: Bool {
        sortOption == .custom && selectedProviderFilter == nil && statusFilter == .all && searchText.isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if !store.hasConfiguredService && store.instances.isEmpty {
                    onboardingEmptyState
                } else {
                    serverList
                }
            }
            .navigationTitle("VPS Monitor")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(item: $selectedInstance) { instance in
                ServerDetailView(instance: instance, store: store)
            }
            .toolbar { toolbarContent }
            .sheet(isPresented: $isChoosingTraffic) {
                TrafficSelectionSheet(store: store)
            }
            .sheet(isPresented: $isShowingAddSource) {
                SourceEditorSheet(store: store, existing: nil)
            }
        }
    }

    private var serverList: some View {
        let servers = filteredInstances
        return List {
            Section {
                summaryRow
                if let banner = store.connectionBanner {
                    warningRow(title: "服务连接异常", detail: banner)
                }
                if let liveError = store.liveRefreshError {
                    warningRow(title: "阿里云实时查询失败", detail: liveError)
                }
            }

            Section {
                ForEach(servers) { instance in
                    Button {
                        selectedInstance = instance
                    } label: {
                        serverLabel(instance)
                    }
                    .foregroundStyle(.primary)
                    .listRowInsets(
                        showsCards
                            ? EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
                            : EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)
                    )
                }
                .onMove { offsets, destination in
                    var ordered = servers
                    ordered.move(fromOffsets: offsets, toOffset: destination)
                    store.commitInstanceOrder(ordered)
                }
                .moveDisabled(!canReorder)
            } header: {
                if let activeFilterTitle {
                    HStack {
                        Text("\(activeFilterTitle) · \(servers.count) 台")
                        Spacer()
                        Button("清除筛选", action: clearFilters)
                            .font(.footnote)
                    }
                    .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(10)
        // With spacing between rows, an inset grouped list draws every row as its own card.
        .listRowSpacing(showsCards ? 10 : 0)
        .contentMargins(.top, 4, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 40)
        .environment(\.editMode, $editMode)
        .accessibilityIdentifier("serverList")
        .refreshable { await store.refreshAll() }
        .modifier(CollapsedSearch(text: $searchText, isPresented: $isSearching))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .overlay {
            if servers.isEmpty, !store.instances.isEmpty {
                if searchText.isEmpty {
                    ContentUnavailableView("没有匹配的 VPS", systemImage: "line.3.horizontal.decrease")
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        }
    }

    @ViewBuilder
    private func serverLabel(_ instance: MonitoredInstance) -> some View {
        let name = store.displayName(for: instance)
        let country = store.effectiveCountryCode(for: instance)
        let reset = store.effectiveResetTime(for: instance)
        if showsCards {
            ServerCard(instance: instance, displayName: name, countryCode: country, effectiveResetTime: reset)
        } else {
            ServerRow(instance: instance, displayName: name, countryCode: country, effectiveResetTime: reset)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { withAnimation { editMode = .inactive } }
            }
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                moreMenu
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            if !store.instances.isEmpty {
                Picker("显示方式", selection: $displayStyle) {
                    ForEach(DisplayStyle.allCases) { style in
                        Label(style.title, systemImage: style.icon).tag(style)
                    }
                }
                .pickerStyle(.inline)

                Picker(selection: $statusFilter) {
                    ForEach(StatusFilter.allCases) { filter in
                        Text("\(filter.rawValue)（\(filterCount(filter))）").tag(filter)
                    }
                } label: {
                    Label("筛选", systemImage: "line.3.horizontal.decrease")
                }
                .pickerStyle(.menu)

                Picker(selection: $sortOption) {
                    ForEach(ServerSortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Label("排序方式", systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)

                Button("拖动排序", systemImage: "line.3.horizontal") {
                    sortOption = .custom
                    clearFilters()
                    withAnimation { editMode = .active }
                }
                Divider()
            }
            Button("刷新", systemImage: "arrow.clockwise") {
                Task { await store.refreshAll() }
            }
            .disabled(store.isRefreshing || !store.hasConfiguredService)
            Button("刷新阿里云实时流量", systemImage: "bolt.horizontal") {
                Task { await store.refreshAliyunLive() }
            }
            .disabled(store.isRefreshingAliyun || !store.hasConfiguredService)
            Divider()
            Button("添加监控服务", systemImage: "plus") {
                isShowingAddSource = true
            }
        } label: {
            Label("更多", systemImage: "ellipsis")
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

    private var activeFilterTitle: String? {
        let parts = [statusFilter == .all ? nil : statusFilter.rawValue, selectedProviderFilter].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func clearFilters() {
        statusFilter = .all
        selectedProviderFilter = nil
        searchText = ""
    }

    private func filterCount(_ filter: StatusFilter) -> Int {
        store.instances.count(where: { matches($0, filter) })
    }

    /// Everything about the whole fleet in two lines.
    private var summaryRow: some View {
        let providers = store.providersSummary
        let traffic = store.overviewTraffic
        let scope = store.trafficSelection == nil ? "全部 VPS" : "已选 \(store.trafficIncludedIDs.count) 台"
        let percent = traffic.total > 0 ? traffic.used / traffic.total * 100 : nil
        let attention = filterCount(.attention)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(VPSFormat.bytes(traffic.used))
                    .font(.headline)
                if traffic.total > 0 {
                    Text("/ \(VPSFormat.bytes(traffic.total))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button {
                    isChoosingTraffic = true
                } label: {
                    HStack(spacing: 2) {
                        Text(scope)
                        Image(systemName: "chevron.down").imageScale(.small)
                    }
                    .font(.caption)
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("流量统计范围，\(scope)")
                .accessibilityIdentifier("trafficScope")
                Spacer(minLength: 8)
                if let percent {
                    Text(VPSFormat.percent(percent))
                        .font(.subheadline.weight(.semibold))
                }
            }
            if let percent {
                ProgressView(value: min(100, max(0, percent)), total: 100)
                    .tint(VPSFormat.trafficColor(percent: percent))
            }
            HStack(spacing: 10) {
                healthCount("在线", store.onlineCount, of: store.totalCount)
                if providers.total > 0 {
                    healthCount("供应商", providers.ok, of: providers.total)
                }
                if attention > 0, statusFilter != .attention {
                    Button("\(attention) 台需关注") { statusFilter = .attention }
                        .buttonStyle(.borderless)
                }
                Spacer(minLength: 0)
                if let lastRefreshAt = store.lastRefreshAt {
                    Text("\(lastRefreshAt.formatted(date: .omitted, time: .shortened)) 更新")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
        .monospacedDigit()
        .lineLimit(1)
        .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    }

    private func healthCount(_ title: String, _ value: Int, of total: Int) -> some View {
        HStack(spacing: 4) {
            StatusDot(color: value == total ? .green : .orange)
            Text("\(title) \(value)/\(total)")
        }
    }

    private func warningRow(title: String, detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

/// Chooses which VPS the traffic overview adds up. Changes are saved as they are made.
private struct TrafficSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: IOSMonitorStore

    private var isEverythingSelected: Bool { store.trafficSelection == nil }

    var body: some View {
        NavigationStack {
            List(selection: $store.trafficIncludedIDs) {
                Section {
                    ForEach(store.instances) { instance in
                        row(instance)
                    }
                } footer: {
                    Text("首页顶部的流量只统计勾选的 VPS，选择会自动保存，不影响下方列表和小组件。全选时，以后新增的 VPS 也会自动计入。")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("流量统计范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEverythingSelected ? "全不选" : "全选") {
                        store.trafficIncludedIDs = isEverythingSelected ? [] : Set(store.instances.map(\.id))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func row(_ instance: MonitoredInstance) -> some View {
        let quota = instance.observation
        let used = quota.quotaNumber("traffic_used_bytes")
        let total = quota.quotaNumber("traffic_total_bytes") ?? 0
        let usage = [used.map { VPSFormat.bytes($0) }, total > 0 ? VPSFormat.bytes(total) : nil]
            .compactMap(\.self).joined(separator: " / ")
        let flag = store.effectiveCountryCode(for: instance).map(CountryCatalog.flag(for:)) ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            Text([flag, store.displayName(for: instance)].filter { !$0.isEmpty }.joined(separator: " "))
            Text([quota.providerDisplayName, usage].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .lineLimit(1)
    }
}

/// System search that takes no room until it is needed: a toolbar button on iOS 26 and later, and the
/// standard pull-down field on earlier versions.
private struct CollapsedSearch: ViewModifier {
    @Binding var text: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        let searchable = content.searchable(text: $text, isPresented: $isPresented, prompt: "名称、供应商或区域")
        if #available(iOS 26.0, *) {
            searchable.searchToolbarBehavior(.minimize)
        } else {
            searchable
        }
    }
}

private struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

/// One server in three tight lines: name, state with provider and load, then traffic.
private struct ServerRow: View {
    let instance: MonitoredInstance
    let displayName: String
    let countryCode: String?
    let effectiveResetTime: Date?

    private var server: InstanceObservation { instance.observation }
    private var isUnlimited: Bool { server.quota["traffic_unlimited"]?.bool == true }

    var body: some View {
        HStack(spacing: 10) {
            flag
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                HStack(spacing: 4) {
                    StatusDot(color: server.normalizedState.color)
                    Text(status)
                }
                Text(([usage] + [reset].compactMap { $0 }).joined(separator: " · "))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.85)
            Spacer(minLength: 6)
            traffic
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 38 }
        .monospacedDigit()
        .lineLimit(1)
        .contentShape(Rectangle())
    }

    private var flag: some View {
        Group {
            if let countryCode {
                Text(CountryCatalog.flag(for: countryCode)).font(.title3)
            } else {
                Image(systemName: "server.rack").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(width: 28)
        .accessibilityHidden(true)
    }

    /// State (or data age when it is old), provider, and the load figures the provider really reports.
    private var status: String {
        var parts = [
            server.isStale ? "数据来自 \(VPSFormat.relative(server.observedAt))" : server.normalizedState.label,
            server.providerDisplayName
        ]
        if let cpu = server.metric("cpu_percent") { parts.append("CPU \(VPSFormat.percent(cpu))") }
        if let memory = server.memoryPercent { parts.append("内存 \(VPSFormat.percent(memory))") }
        return parts.joined(separator: " · ")
    }

    private var usage: String {
        if isUnlimited { return "无限流量" }
        guard let used = server.quotaNumber("traffic_used_bytes") else { return "暂无流量数据" }
        guard let total = server.quotaNumber("traffic_total_bytes"), total > 0 else {
            return "已用 \(VPSFormat.bytes(used))"
        }
        return "\(VPSFormat.bytes(used)) / \(VPSFormat.bytes(total))"
    }

    private var reset: String? {
        guard let effectiveResetTime else { return nil }
        guard effectiveResetTime > .now else {
            return "\(effectiveResetTime.formatted(.dateTime.month(.twoDigits).day(.twoDigits))) 重置"
        }
        return "\(VPSFormat.relative(date: effectiveResetTime))重置"
    }

    @ViewBuilder
    private var traffic: some View {
        if isUnlimited {
            Image(systemName: "infinity")
                .foregroundStyle(.secondary)
                .accessibilityLabel("无限流量")
        } else if let percent = server.trafficPercent {
            VStack(alignment: .trailing, spacing: 5) {
                Text(VPSFormat.percent(percent))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(percent >= 80 ? VPSFormat.trafficColor(percent: percent) : .primary)
                ProgressView(value: min(100, max(0, percent)), total: 100)
                    .tint(VPSFormat.trafficColor(percent: percent))
                    .accessibilityHidden(true)
            }
            .frame(width: 64)
        }
    }
}

/// The detailed display style. The list row supplies the card background.
private struct ServerCard: View {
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
        .contentShape(Rectangle())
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
