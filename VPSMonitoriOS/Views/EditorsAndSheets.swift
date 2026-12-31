import SwiftUI
import VPSMonitorCore

struct SourceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: IOSMonitorStore
    let existing: MonitorSource?

    @State private var name: String = ""
    @State private var baseURL: String = "https://"
    @State private var bearerToken: String = ""
    @State private var isTesting = false
    @State private var testResultMessage: String?
    @State private var testResultSuccess = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称（例如：主监控服务）", text: $name)
                    TextField("HTTPS 服务地址（例如：https://vps.example.com）", text: $baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("服务地址")
                } footer: {
                    Text("iOS 版通过 HTTPS 直接访问 vpsmonitor-api 服务，无需 SSH 隧道。")
                }

                Section {
                    SecureField("Bearer Token（可选，推荐开启鉴权）", text: $bearerToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("访问凭证")
                } footer: {
                    Text("Token 将安全保存在系统钥匙串（Keychain）中，并与桌面小组件共享，不会明文写入偏好设置。")
                }

                Section {
                    Button {
                        Task { await runConnectionTest() }
                    } label: {
                        HStack {
                            Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                            Spacer()
                            if isTesting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let message = testResultMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: testResultSuccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(testResultSuccess ? .green : .red)
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(testResultSuccess ? Color.primary : Color.red)
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "添加监控服务" : "编辑监控服务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValidURL)
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    baseURL = existing.baseURL
                    bearerToken = store.bearerToken(for: existing)
                }
            }
        }
    }

    private var isValidURL: Bool {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            return false
        }
        return true
    }

    private func runConnectionTest() async {
        isTesting = true
        testResultMessage = nil
        defer { isTesting = false }
        do {
            let summary = try await store.testConnection(baseURL: baseURL, bearerToken: bearerToken)
            testResultSuccess = true
            testResultMessage = "连接成功：在线 \(summary.instancesOnline)/\(summary.instancesTotal) 台，供应商 \(summary.providersOk)/\(summary.providersTotal)。"
        } catch {
            testResultSuccess = false
            testResultMessage = error.localizedDescription
        }
    }

    private func save() {
        if var existing {
            existing.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "监控服务" : name.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            store.updateSource(existing, bearerToken: bearerToken)
        } else {
            store.addSource(name: name, baseURL: baseURL, bearerToken: bearerToken)
        }
    }
}

struct AliasEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("自定义备注名称", text: $text)
                } header: {
                    Text("备注名")
                } footer: {
                    Text("原名称：\(instance.observation.displayName)。留空将恢复原名称。")
                }
                if store.alias(for: instance) != nil {
                    Section {
                        Button("恢复原名称", role: .destructive) {
                            store.setAlias(nil, for: instance)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("修改备注名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.setAlias(text, for: instance)
                        dismiss()
                    }
                }
            }
            .onAppear {
                text = store.alias(for: instance) ?? ""
            }
        }
        .presentationDetents([.medium])
    }
}

struct CountryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore
    @State private var query = ""

    private var filtered: [VPSCountry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return CountryCatalog.all }
        return CountryCatalog.all.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed) ||
                $0.code.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if store.effectiveCountryCode(for: instance) != nil {
                    Section {
                        Button("清除国旗显示", role: .destructive) {
                            store.setCountryOverride(nil, for: instance)
                            dismiss()
                        }
                    }
                }
                Section {
                    ForEach(filtered) { country in
                        Button {
                            store.setCountryOverride(country.code, for: instance)
                            dismiss()
                        } label: {
                            HStack {
                                Text(country.flag).font(.title3)
                                Text(country.name).foregroundStyle(.primary)
                                Spacer()
                                Text(country.code)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if store.effectiveCountryCode(for: instance) == country.code {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索国家或地区")
            .navigationTitle("选择国家或地区")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct ResetTimeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore

    @State private var selectedDate = Date.now
    @State private var autoAdvance = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("下次流量重置时间", selection: $selectedDate)
                    Toggle("到期后按月自动顺延", isOn: $autoAdvance)
                } footer: {
                    Text("设置后将覆盖供应商返回的时间，并可通过 iCloud 同步到 Mac 端。")
                }
                if store.manualResetTime(for: instance) != nil {
                    Section {
                        Button("清除手动设置", role: .destructive) {
                            store.setManualResetTime(nil, autoAdvance: false, for: instance)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("流量重置时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.setManualResetTime(selectedDate, autoAdvance: autoAdvance, for: instance)
                        dismiss()
                    }
                }
            }
            .onAppear {
                selectedDate = store.effectiveResetTime(for: instance) ?? Date.now
                autoAdvance = store.manualResetTime(for: instance) == nil ? true : store.isAutoAdvanceEnabled(for: instance)
            }
        }
        .presentationDetents([.medium])
    }
}
