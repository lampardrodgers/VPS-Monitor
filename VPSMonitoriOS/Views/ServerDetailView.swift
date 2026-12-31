import SwiftUI
import UIKit
import VPSMonitorCore

struct ServerDetailView: View {
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore

    @State private var isEditingAlias = false
    @State private var isSelectingCountry = false
    @State private var isEditingResetTime = false
    @State private var areIPAddressesRevealed = false
    @State private var copiedIP: String?

    private var current: MonitoredInstance {
        store.instances.first(where: { $0.id == instance.id }) ?? instance
    }

    private var server: InstanceObservation { current.observation }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                identityCard
                if !server.ipAddresses.isEmpty {
                    ipAddressCard
                }
                resourceGrid
                trafficCard
                IOSHistoryChartView(instance: current, store: store)
                detailsCard
                rawFieldsCard
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(store.displayName(for: current))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isEditingAlias) {
            AliasEditorSheet(instance: current, store: store)
        }
        .sheet(isPresented: $isSelectingCountry) {
            CountryPickerSheet(instance: current, store: store)
        }
        .sheet(isPresented: $isEditingResetTime) {
            ResetTimeEditorSheet(instance: current, store: store)
        }
    }

    private var identityCard: some View {
        IOSSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(server.normalizedState.color)
                            .frame(width: 8, height: 8)
                        Text(server.normalizedState.label)
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(server.normalizedState.color.opacity(0.14), in: Capsule())

                    if server.isStale {
                        Label("数据陈旧", systemImage: "clock.badge.exclamationmark")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(VPSFormat.relative(server.observedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button {
                        isSelectingCountry = true
                    } label: {
                        if let code = store.effectiveCountryCode(for: current) {
                            Text(CountryCatalog.flag(for: code))
                                .font(.largeTitle)
                        } else {
                            Image(systemName: "flag.circle")
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(store.displayName(for: current))
                                .font(.title3.weight(.semibold))
                            Button {
                                isEditingAlias = true
                            } label: {
                                Image(systemName: "pencil.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Text("\(server.providerDisplayName) · \(current.source.name)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
    }

    private var ipAddressCard: some View {
        let addresses = server.ipAddresses
        return IOSSectionCard(title: "IP 地址", symbol: "network") {
            HStack {
                Text(areIPAddressesRevealed ? "点击任意地址复制" : "已默认脱敏保护")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        areIPAddressesRevealed.toggle()
                    }
                } label: {
                    Label(areIPAddressesRevealed ? "隐藏" : "显示", systemImage: areIPAddressesRevealed ? "eye.slash" : "eye")
                        .font(.caption.weight(.medium))
                }
            }

            VStack(spacing: 8) {
                ForEach(addresses.ipv4, id: \.self) { ip in
                    ipRow(label: "IPv4", address: ip)
                }
                ForEach(addresses.ipv6, id: \.self) { ip in
                    ipRow(label: "IPv6", address: ip)
                }
            }
        }
    }

    private func ipRow(label: String, address: String) -> some View {
        let display = areIPAddressesRevealed ? address : IPAddressPrivacy.masked(address)
        let isCopied = copiedIP == address
        return Button {
            UIPasteboard.general.string = address
            copiedIP = address
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                if copiedIP == address { copiedIP = nil }
            }
        } label: {
            HStack(spacing: 8) {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .leading)
                Text(display)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(isCopied ? .green : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var resourceGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            IOSMetricTile(
                title: "CPU",
                value: VPSFormat.percent(server.metric("cpu_percent")),
                detail: cpuDetail,
                symbol: "cpu"
            )
            IOSMetricTile(
                title: "内存",
                value: VPSFormat.percent(server.memoryPercent),
                detail: usageDetail(server.memoryUsed, server.metric("memory_total_bytes")),
                symbol: "memorychip"
            )
            IOSMetricTile(
                title: "磁盘",
                value: VPSFormat.percent(server.diskPercent),
                detail: usageDetail(server.metric("disk_used_bytes"), server.metric("disk_total_bytes")),
                symbol: "internaldrive"
            )
            IOSMetricTile(
                title: "网络",
                value: VPSFormat.bitrate(server.metric("network_in_bps")),
                detail: "上传 \(VPSFormat.bitrate(server.metric("network_out_bps")))",
                symbol: "network"
            )
        }
    }

    private var trafficCard: some View {
        IOSSectionCard(title: "周期流量", symbol: "arrow.up.arrow.down") {
            if server.quota["traffic_unlimited"]?.bool == true {
                HStack {
                    Text("无限流量 / 带宽型")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "infinity")
                        .foregroundStyle(.blue)
                }
            } else if let used = server.quotaNumber("traffic_used_bytes"),
                      let total = server.quotaNumber("traffic_total_bytes"),
                      total > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("已使用 \(VPSFormat.bytes(used))")
                            .font(.subheadline.monospacedDigit())
                        Spacer()
                        Text(VPSFormat.percent(server.trafficPercent))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    Text("总额度 \(VPSFormat.bytes(total)) · 剩余 \(VPSFormat.bytes(max(0, total - used)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    TrafficProgressBar(
                        progress: min(1, used / total),
                        color: VPSFormat.trafficColor(percent: server.trafficPercent),
                        height: 8
                    )
                }
            } else if let used = server.quotaNumber("traffic_used_bytes") {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("已使用 \(VPSFormat.bytes(used))")
                            .font(.headline.monospacedDigit())
                        Spacer()
                        Text("总额度未提供")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.blue)
                    }
                    TrafficProgressBar(progress: 1, color: .blue, height: 8)
                }
            } else {
                Text("此供应商未提供流量数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("重置时间")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(formattedResetTime)
                        .font(.subheadline.monospacedDigit())
                    Text(resetTimeSource)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button(store.manualResetTime(for: current) == nil ? "设置" : "修改") {
                    isEditingResetTime = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var detailsCard: some View {
        IOSSectionCard(title: "实例信息", symbol: "info.circle") {
            VStack(spacing: 9) {
                if store.alias(for: current) != nil {
                    IOSDetailRow(label: "原名称", value: server.displayName)
                }
                IOSDetailRow(label: "实例标识", value: server.instanceKey)
                IOSDetailRow(label: "区域", value: server.metadataText("region", "location", "datacenter", "node") ?? VPSFormat.empty)
                IOSDetailRow(label: "系统", value: server.metadataText("os", "os_name", "template", "operating_system") ?? VPSFormat.empty)
                IOSDetailRow(label: "套餐", value: server.metadataText("plan_name", "plan_id", "package", "product") ?? VPSFormat.empty)
                IOSDetailRow(label: "到期时间", value: server.metadataText("expires_at", "expire_at", "expiry", "due_date") ?? VPSFormat.empty)
                IOSDetailRow(
                    label: "采集时间",
                    value: VPSFormat.date(server.observedAt)?.formatted(date: .numeric, time: .standard) ?? VPSFormat.empty
                )
            }
        }
    }

    private var rawFieldsCard: some View {
        IOSSectionCard {
            DisclosureGroup("原始采集字段") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(server.quota.keys.sorted(), id: \.self) { key in
                        IOSDetailRow(label: "quota.\(key)", value: server.quota[key]?.string ?? VPSFormat.empty)
                    }
                    ForEach(server.metrics.keys.sorted(), id: \.self) { key in
                        IOSDetailRow(label: "metrics.\(key)", value: server.metrics[key]?.string ?? VPSFormat.empty)
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    private var cpuDetail: String {
        if let cores = server.metadata["cpu_cores"]?.number ?? server.metadata["vcpu"]?.number {
            return "\(Int(cores)) vCPU"
        }
        return "使用率"
    }

    private func usageDetail(_ used: Double?, _ total: Double?) -> String {
        guard let used, let total else { return "暂无" }
        return "\(VPSFormat.bytes(used)) / \(VPSFormat.bytes(total))"
    }

    private var formattedResetTime: String {
        guard let date = store.effectiveResetTime(for: current) else { return "未提供" }
        return date.formatted(date: .numeric, time: .shortened)
    }

    private var resetTimeSource: String {
        if store.manualResetTime(for: current) != nil {
            return store.isAutoAdvanceEnabled(for: current) ? "手动设置 · 按月自动顺延" : "手动设置"
        }
        return server.quota["traffic_reset_at"]?.string != nil ? "来自供应商 API" : "可点击右侧手动设置"
    }
}

struct IOSSectionCard<Content: View>: View {
    var title: String?
    var symbol: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 6) {
                    if let symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(.secondary)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct IOSMetricTile: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct IOSDetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
    }
}
