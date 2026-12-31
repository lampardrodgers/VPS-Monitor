import SwiftUI
import VPSMonitorCore
import WidgetKit

struct SettingsView: View {
    @ObservedObject var store: IOSMonitorStore
    @State private var editingSource: MonitorSource?
    @State private var isAddingSource = false
    @State private var retentionStatusMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                sourcesSection
                widgetSection
                cloudSyncSection
                aboutSection
            }
            .navigationTitle("设置")
            .sheet(isPresented: $isAddingSource) {
                SourceEditorSheet(store: store, existing: nil)
            }
            .sheet(item: $editingSource) { source in
                SourceEditorSheet(store: store, existing: source)
            }
        }
    }

    private var sourcesSection: some View {
        Section {
            if store.sources.isEmpty {
                Text("尚未添加任何监控服务")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.sources) { source in
                    HStack(spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { source.isEnabled },
                            set: { store.setSourceEnabled(source, enabled: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(source.name)
                                        .font(.headline)
                                    if !store.bearerToken(for: source).isEmpty {
                                        Image(systemName: "lock.shield.fill")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Text(source.normalizedBaseURL)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let error = store.sourceErrors[source.id] {
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .onTapGesture {
                            editingSource = source
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("删除", role: .destructive) {
                            store.deleteSource(source)
                        }
                        Button("编辑") {
                            editingSource = source
                        }
                        .tint(.blue)
                    }
                }
            }

            Button {
                isAddingSource = true
            } label: {
                Label("添加监控服务", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("监控服务（HTTPS API）")
        } footer: {
            Text("点击服务可编辑地址或更新 Bearer Token；左滑可删除。")
        }
    }

    private var widgetSection: some View {
        Section {
            NavigationLink {
                WidgetPreviewView(store: store)
            } label: {
                Label("预览桌面与锁屏小组件", systemImage: "rectangle.3.group")
            }

            Picker("小组件默认排序", selection: $store.widgetDefaultSort) {
                ForEach(WidgetSortMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Button {
                store.publishWidgetSnapshot(reloadTimelines: true)
            } label: {
                Label("立即刷新桌面小组件", systemImage: "square.grid.2x2")
            }
        } header: {
            Text("桌面与锁屏小组件")
        } footer: {
            Text("小组件支持小号、中号、大号和锁屏规格，每 15 分钟自动后台更新一次，长按桌面小组件可自定义排序或指定固定关注的 VPS。")
        }
    }

    private var cloudSyncSection: some View {
        Section {
            Toggle("启用 iCloud 偏好同步", isOn: Binding(
                get: { store.cloudSyncEnabled },
                set: { store.setCloudSyncEnabled($0) }
            ))

            HStack {
                Label(store.cloudSyncStatus.title, systemImage: store.cloudSyncStatus.systemImage)
                Spacer()
                if let last = store.lastCloudSyncAt {
                    Text(VPSFormat.relative(date: last))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let detail = store.cloudSyncStatus.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if store.cloudSyncEnabled {
                Button("立即同步 iCloud") {
                    Task { await store.syncCloudPreferencesNow() }
                }
            }
        } header: {
            Text("iCloud 跨设备同步")
        } footer: {
            Text("与 macOS 版共享同一个 CloudKit 私有容器，自动同步自定义备注名、国旗、手动重置时间与节点顺序。")
        }
    }

    private var aboutSection: some View {
        Section("关于") {
            HStack {
                Text("版本")
                Spacer()
                Text(appVersionString)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HStack {
                Text("App Group")
                Spacer()
                Text(SharedAppIdentifiers.appGroup)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var appVersionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}
