import SwiftUI
import VPSMonitorCore

/// Widget settings: every change is saved at once and applied to the widgets on the home screen.
struct WidgetPreviewView: View {
    @ObservedObject var store: IOSMonitorStore
    @State private var isShowingPicker = false

    private var preferences: WidgetPreferences { store.widgetPreferences }

    var body: some View {
        let snapshot = WidgetSnapshotCache.load().flatMap { $0.items.isEmpty ? nil : $0 } ?? .placeholder
        Form {
            Section {
                Picker("排序方式", selection: $store.widgetPreferences.sortMode) {
                    ForEach(WidgetSortMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Picker("右上角流量", selection: $store.widgetPreferences.headerTrafficScope) {
                    ForEach(WidgetHeaderTrafficScope.allCases, id: \.self) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                Button {
                    isShowingPicker = true
                } label: {
                    HStack {
                        Text("显示的 VPS")
                            .foregroundStyle(Color.primary)
                        Spacer()
                        Text(preferences.selectedIDs.isEmpty ? "全部" : "已选 \(preferences.selectedIDs.count) 台")
                            .foregroundStyle(Color.secondary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                }
                .accessibilityIdentifier("widgetInstancePicker")
                if !preferences.selectedIDs.isEmpty {
                    Toggle("只显示选中的 VPS", isOn: $store.widgetPreferences.onlyShowSelected)
                }
            } header: {
                Text("显示方案")
            } footer: {
                let saved = "修改后自动保存并应用到桌面。需要某个小组件与众不同时，长按它选择「编辑小组件」单独设置。"
                Text(preferences.selectedIDs.isEmpty ? saved : "选中的 VPS 按勾选顺序排在最前。" + saved)
            }

            Section {
                WidgetUpdateButton(store: store)
            }

            Section("预览") {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        preview(snapshot, style: .small, title: "小号", width: 164, height: 164)
                        VStack(alignment: .leading, spacing: 12) {
                            lockScreenPreview(snapshot, style: .circular)
                                .frame(width: 64, height: 64)
                            lockScreenPreview(snapshot, style: .rectangular)
                                .frame(height: 62)
                        }
                        .padding(.top, 22)
                    }
                    preview(snapshot, style: .medium, title: "中号", width: nil, height: 164)
                    preview(snapshot, style: .large, title: "大号", width: nil, height: 362)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("小组件设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingPicker) {
            WidgetInstanceMultiPickerSheet(
                items: snapshot.items,
                selectedIDs: $store.widgetPreferences.selectedIDs
            )
        }
    }

    private func preview(
        _ snapshot: WidgetSnapshot,
        style: VPSWidgetContentView.LayoutStyle,
        title: String,
        width: CGFloat?,
        height: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
            VPSWidgetContentView(snapshot: snapshot, preferences: preferences, style: style)
                .padding(style.contentPadding)
                .frame(maxWidth: width ?? .infinity)
                .frame(width: width, height: height)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
        }
    }

    private func lockScreenPreview(
        _ snapshot: WidgetSnapshot,
        style: VPSWidgetContentView.LayoutStyle
    ) -> some View {
        VPSWidgetContentView(snapshot: snapshot, preferences: preferences, style: style)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
    }
}

/// "Update now" row that shows progress and then what happened.
struct WidgetUpdateButton: View {
    @ObservedObject var store: IOSMonitorStore

    var body: some View {
        Button {
            Task { await store.updateWidgetsNow() }
        } label: {
            HStack {
                Label(
                    store.widgetUpdate == .updating ? "正在更新…" : "立即更新小组件",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                Spacer()
                if store.widgetUpdate == .updating {
                    ProgressView()
                }
            }
        }
        .disabled(store.widgetUpdate == .updating)
        .sensoryFeedback(trigger: store.widgetUpdate) { _, state in
            switch state {
            case .updated: .success
            case .failed: .error
            case .idle, .updating: nil
            }
        }

        switch store.widgetUpdate {
        case .idle, .updating:
            EmptyView()
        case let .updated(message):
            resultRow(message, symbol: "checkmark.circle.fill", color: .green)
        case let .failed(message):
            resultRow(message, symbol: "exclamationmark.triangle.fill", color: .orange)
        }
    }

    private func resultRow(_ message: String, symbol: String, color: Color) -> some View {
        Label {
            Text(message)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.footnote)
        .accessibilityIdentifier("widgetUpdateResult")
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
                    Text("按点击顺序排列。只选 1 台时，小号小组件会用大字单独展示它。")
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
