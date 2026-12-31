import SwiftUI
import VPSMonitorCore

struct ProvidersView: View {
    @ObservedObject var store: IOSMonitorStore
    let onSelectProvider: (String) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if store.allProviders.isEmpty {
                    ContentUnavailableView(
                        "暂无供应商状态",
                        systemImage: "building.2",
                        description: Text("连接监控服务并刷新后，这里会显示各供应商的最新采集结果。")
                    )
                } else {
                    List(store.allProviders) { item in
                        Button {
                            onSelectProvider(item.provider)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(item.ok ? .green : .orange)
                                    Text(displayName(for: item.provider))
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(item.instanceCount) 台")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                HStack {
                                    Text(item.provider)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    Text("采集于 \(VPSFormat.relative(item.lastCollectedAt))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                if let error = item.lastError, !error.isEmpty {
                                    Text(error)
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .refreshable {
                        await store.refreshAll()
                    }
                }
            }
            .navigationTitle("供应商状态")
        }
    }

    private func displayName(for provider: String) -> String {
        InstanceObservation(
            provider: provider,
            instanceKey: "",
            displayName: "",
            observedAt: ""
        ).providerDisplayName
    }
}
