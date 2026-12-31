import SwiftUI
import VPSMonitorCore

struct WidgetPreviewView: View {
    @ObservedObject var store: IOSMonitorStore
    @State private var sortMode: WidgetSortMode = .highestTraffic
    @State private var headerTrafficScope: WidgetHeaderTrafficScope = .allVPS
    @State private var selectedIDs: [String] = []
    @State private var onlyShowSelected = true
    @State private var isShowingPicker = false

    private var liveSnapshot: WidgetSnapshot {
        WidgetSnapshotCache.load() ?? .placeholder
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                controlsCard

                VStack(alignment: .leading, spacing: 8) {
                    Text(onlyShowSelected && selectedIDs.count == 1
                         ? "小号（Small · 单节点专注）& 锁屏小组件"
                         : "小号（Small · 最多 3 台）& 锁屏小组件")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 14) {
                        widgetCard(width: 164, height: 164, padding: 11) {
                            VPSWidgetContentView(
                                snapshot: liveSnapshot,
                                sortMode: sortMode,
                                selectedIDs: selectedIDs,
                                onlyShowSelected: onlyShowSelected,
                                headerTrafficScope: headerTrafficScope,
                                isConfigured: true,
                                style: .small
                            )
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            VPSWidgetContentView(
                                snapshot: liveSnapshot,
                                sortMode: sortMode,
                                selectedIDs: selectedIDs,
                                onlyShowSelected: onlyShowSelected,
                                headerTrafficScope: headerTrafficScope,
                                isConfigured: true,
                                style: .circular
                            )
                            .frame(width: 64, height: 64)
                            .padding(8)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                            VPSWidgetContentView(
                                snapshot: liveSnapshot,
                                sortMode: sortMode,
                                selectedIDs: selectedIDs,
                                onlyShowSelected: onlyShowSelected,
                                headerTrafficScope: headerTrafficScope,
                                isConfigured: true,
                                style: .rectangular
                            )
                            .frame(width: 164, height: 62)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("中号（Medium · 最多 4 台）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    widgetCard(width: nil, height: 166) {
                        VPSWidgetContentView(
                            snapshot: liveSnapshot,
                            sortMode: sortMode,
                            selectedIDs: selectedIDs,
                            onlyShowSelected: onlyShowSelected,
                            headerTrafficScope: headerTrafficScope,
                            isConfigured: true,
                            style: .medium
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("大号（Large · 最多 8 台）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    widgetCard(width: nil, height: 358) {
                        VPSWidgetContentView(
                            snapshot: liveSnapshot,
                            sortMode: sortMode,
                            selectedIDs: selectedIDs,
                            onlyShowSelected: onlyShowSelected,
                            headerTrafficScope: headerTrafficScope,
                            isConfigured: true,
                            style: .large
                        )
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("小组件样式预览")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingPicker) {
            WidgetInstanceMultiPickerSheet(
                items: liveSnapshot.items,
                selectedIDs: $selectedIDs
            )
        }
        .onAppear {
            sortMode = store.widgetDefaultSort
        }
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("排序方式", selection: $sortMode) {
                ForEach(WidgetSortMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Picker("右上角流量统计", selection: $headerTrafficScope) {
                ForEach(WidgetHeaderTrafficScope.allCases, id: \.self) { scope in
                    Text(scope.shortTitle).tag(scope)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Button {
                    isShowingPicker = true
                } label: {
                    Label(
                        selectedIDs.isEmpty ? "指定要展示的 VPS（多选）" : "已指定 \(selectedIDs.count) 台 VPS",
                        systemImage: "checklist"
                    )
                    .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !selectedIDs.isEmpty {
                    Button("清空") {
                        selectedIDs = []
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if !selectedIDs.isEmpty {
                Toggle("仅显示指定节点（关闭则其余按排序补齐）", isOn: $onlyShowSelected)
                    .font(.caption)
            } else {
                Text("添加到桌面后，长按任意小组件点「编辑小组件」即可独立多选 VPS，并切换右上角显示全部总流量或仅统计展示中的节点流量。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func widgetCard<Content: View>(
        width: CGFloat?,
        height: CGFloat,
        padding: CGFloat = 13,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(padding)
            .frame(maxWidth: width ?? .infinity)
            .frame(width: width, height: height)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}

private struct WidgetInstanceMultiPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let items: [WidgetInstanceItem]
    @Binding var selectedIDs: [String]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { item in
                        let selectedIndex = selectedIDs.firstIndex(of: item.id)
                        Button {
                            if let idx = selectedIndex {
                                selectedIDs.remove(at: idx)
                            } else {
                                selectedIDs.append(item.id)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                if !item.flag.isEmpty {
                                    Text(item.flag)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .foregroundStyle(.primary)
                                    Text(item.providerDisplayName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let idx = selectedIndex {
                                    Text("#\(idx + 1)")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor, in: Capsule())
                                } else {
                                    Image(systemName: "circle")
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("按点击顺序排列，可只选 1 台（小号小组件将自动切换为单节点大字专注样式），或选 2~8 台。")
                }
            }
            .navigationTitle("指定展示的 VPS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清空") { selectedIDs = [] }
                        .disabled(selectedIDs.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
