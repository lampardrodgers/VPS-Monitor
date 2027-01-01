import CloudKit
import Combine
import Foundation
import Network
import VPSMonitorCore
import WidgetKit

enum ServerSortOption: String, CaseIterable, Identifiable {
    case custom
    case trafficDesc
    case state
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .custom: "自定义顺序"
        case .trafficDesc: "流量占比最高"
        case .state: "在线状态优先"
        case .name: "按名称排序"
        }
    }
}

enum WidgetUpdateState: Equatable {
    case idle
    case updating
    case updated(String)
    case failed(String)
}

@MainActor
final class IOSMonitorStore: ObservableObject {
    @Published private(set) var sources: [MonitorSource]
    @Published private(set) var instances: [MonitoredInstance]
    @Published private(set) var summaries: [UUID: SummaryResponse] = [:]
    @Published private(set) var providers: [UUID: [ProviderStatus]] = [:]
    @Published private(set) var sourceErrors: [UUID: String] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefreshAt: Date?
    @Published private(set) var isRefreshingAliyun = false
    @Published private(set) var liveRefreshError: String?
    @Published private(set) var lastAliyunLiveAt: Date?
    @Published private(set) var lastAliyunDurationMs: Int?
    @Published private(set) var manualResetTimes: [String: Date]
    @Published private(set) var instanceAliases: [String: String]
    @Published private(set) var autoAdvanceResetTimeIDs: Set<String>
    @Published private(set) var countryOverrides: [String: String]
    @Published private(set) var cloudSyncEnabled: Bool
    @Published private(set) var cloudSyncStatus: CloudSyncStatus
    @Published private(set) var lastCloudSyncAt: Date?
    @Published private(set) var cloudSyncSummary: CloudSyncSummary?
    @Published private(set) var widgetUpdate: WidgetUpdateState = .idle
    /// VPS counted in the home traffic overview. nil counts every VPS, including ones added later.
    @Published private(set) var trafficSelection: Set<String>?
    @Published var widgetPreferences: WidgetPreferences {
        didSet {
            guard widgetPreferences != oldValue else { return }
            widgetPreferences.save(defaults: defaults)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private var order: [String]
    private var resetDayAnchors: [String: Int]
    private var clearedCountryOverrideIDs: Set<String>
    private var syncSnapshot: CloudSyncSnapshot
    private var cloudSyncLoopTask: Task<Void, Never>?
    private var cloudSyncDebounceTask: Task<Void, Never>?
    private var networkMonitor: NWPathMonitor?
    private var networkIsAvailable = true
    private var isApplyingCloudSync = false

    private let cloudSyncService = CloudSyncService()
    private let defaults: UserDefaults
    private let tokenStore: KeychainTokenStore

    private static let syncEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let syncDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(
        defaults: UserDefaults = SharedAppIdentifiers.sharedDefaults,
        tokenStore: KeychainTokenStore = .shared
    ) {
        self.defaults = defaults
        self.tokenStore = tokenStore

        let loadedSources: [MonitorSource] = defaults.data(forKey: SharedDefaultsKeys.sources)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([MonitorSource].self, from: $0) } ?? []
        let loadedInstances: [MonitoredInstance] = defaults.data(forKey: SharedDefaultsKeys.cachedInstances)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([MonitoredInstance].self, from: $0) } ?? []
        let loadedResetTimes: [String: Date] = defaults.data(forKey: SharedDefaultsKeys.manualResetTimes)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: Date].self, from: $0) } ?? [:]
        let loadedAliases: [String: String] = defaults.data(forKey: SharedDefaultsKeys.aliases)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: String].self, from: $0) } ?? [:]
        let loadedAutoAdvance = Set(defaults.stringArray(forKey: SharedDefaultsKeys.autoAdvanceResetTimes) ?? [])
        let loadedAnchors: [String: Int] = defaults.data(forKey: SharedDefaultsKeys.resetDayAnchors)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: Int].self, from: $0) } ?? [:]
        let loadedCountries: [String: String] = defaults.data(forKey: SharedDefaultsKeys.countryOverrides)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: String].self, from: $0) } ?? [:]
        let loadedClearedCountries = Set(defaults.stringArray(forKey: SharedDefaultsKeys.clearedCountryOverrides) ?? [])
        let loadedOrder = defaults.stringArray(forKey: SharedDefaultsKeys.instanceOrder) ?? []
        let loadedSyncSnapshot: CloudSyncSnapshot = defaults.data(forKey: SharedDefaultsKeys.syncSnapshot)
            .flatMap { try? Self.syncDecoder.decode(CloudSyncSnapshot.self, from: $0) }
            ?? CloudSyncSnapshot.bootstrap(
                sources: loadedSources,
                order: loadedOrder,
                aliases: loadedAliases,
                countryOverrides: loadedCountries,
                clearedCountryOverrideIDs: loadedClearedCountries,
                manualResetTimes: loadedResetTimes,
                autoAdvanceResetTimeIDs: loadedAutoAdvance,
                resetDayAnchors: loadedAnchors
            )
        let loadedCloudSyncEnabled = defaults.bool(forKey: SharedDefaultsKeys.cloudSyncEnabled)
        let loadedLastCloudSyncAt = defaults.object(forKey: SharedDefaultsKeys.lastCloudSyncAt) as? Date
        let initialCloudStatus: CloudSyncStatus = if loadedCloudSyncEnabled, let loadedLastCloudSyncAt {
            .synced(loadedLastCloudSyncAt)
        } else {
            loadedCloudSyncEnabled ? .waitingForNetwork : .disabled
        }

        sources = loadedSources
        instances = loadedInstances
        manualResetTimes = loadedResetTimes
        instanceAliases = loadedAliases
        autoAdvanceResetTimeIDs = loadedAutoAdvance
        resetDayAnchors = loadedAnchors
        countryOverrides = loadedCountries
        clearedCountryOverrideIDs = loadedClearedCountries
        order = loadedOrder
        trafficSelection = defaults.stringArray(forKey: SharedDefaultsKeys.trafficSelection).map(Set.init)
        widgetPreferences = WidgetPreferences.load(defaults: defaults)
        lastRefreshAt = defaults.object(forKey: SharedDefaultsKeys.lastRefreshAt) as? Date
        syncSnapshot = loadedSyncSnapshot
        cloudSyncEnabled = loadedCloudSyncEnabled
        lastCloudSyncAt = loadedLastCloudSyncAt
        cloudSyncStatus = initialCloudStatus

        instances = sortedInstances(instances, by: .custom)
        advanceExpiredResetTimes()
        // A widget may have fetched newer data while the app was closed; don't replace it with our cache.
        let savedAt = WidgetSnapshotCache.load(defaults: defaults)?.generatedAt ?? .distantPast
        if (lastRefreshAt ?? .distantPast) >= savedAt {
            publishWidgetSnapshot(reloadTimelines: false)
        }
    }

    deinit {
        cloudSyncLoopTask?.cancel()
        cloudSyncDebounceTask?.cancel()
        networkMonitor?.cancel()
    }

    // MARK: - Computed Summaries

    var enabledSources: [MonitorSource] {
        #if targetEnvironment(simulator)
        sources.filter(\.isEnabled)
        #else
        sources.filter { $0.isEnabled && !$0.isLoopback }
        #endif
    }

    var hasConfiguredService: Bool {
        #if targetEnvironment(simulator)
        !sources.isEmpty
        #else
        !sources.filter({ !$0.isLoopback }).isEmpty
        #endif
    }

    var totalCount: Int { instances.count }

    var onlineCount: Int {
        instances.filter { $0.observation.normalizedState == .online }.count
    }

    var staleCount: Int {
        instances.filter(\.observation.isStale).count
    }

    var allProviders: [ProviderStatus] {
        providers.values.flatMap { $0 }.sorted { $0.provider < $1.provider }
    }

    var providersSummary: (ok: Int, total: Int) {
        let values = providers.values.flatMap { $0 }
        return (values.filter(\.ok).count, values.count)
    }

    /// VPS ticked in the traffic picker. Ticking all of them goes back to counting everything.
    var trafficIncludedIDs: Set<String> {
        get {
            let known = Set(instances.map(\.id))
            return trafficSelection.map(known.intersection) ?? known
        }
        set {
            let known = Set(instances.map(\.id))
            // Keep chosen VPS that are missing right now, e.g. because their source is unreachable.
            let missing = (trafficSelection ?? []).subtracting(known)
            let selection = known.isSubset(of: newValue) ? nil : newValue.union(missing)
            guard selection != trafficSelection else { return }
            trafficSelection = selection
            if let selection {
                defaults.set(selection.sorted(), forKey: SharedDefaultsKeys.trafficSelection)
            } else {
                defaults.removeObject(forKey: SharedDefaultsKeys.trafficSelection)
            }
        }
    }

    /// Traffic for the home overview, limited to the chosen VPS. Widgets have their own setting.
    var overviewTraffic: (used: Double, total: Double) {
        guard trafficSelection != nil else {
            let all = trafficSummary
            return (all.used, all.total)
        }
        let included = trafficIncludedIDs
        let chosen = instances.filter { included.contains($0.id) }.map(\.observation)
        return (
            chosen.reduce(0) { $0 + ($1.quotaNumber("traffic_used_bytes") ?? 0) },
            chosen.reduce(0) { $0 + ($1.quotaNumber("traffic_total_bytes") ?? 0) }
        )
    }

    var trafficSummary: (used: Double, total: Double, unlimited: Int) {
        if !summaries.isEmpty {
            let values = summaries.values
            return (
                values.reduce(0) { $0 + $1.trafficUsedBytes },
                values.reduce(0) { $0 + $1.trafficTotalBytes },
                values.reduce(0) { $0 + $1.instancesUnlimitedTraffic }
            )
        }
        let used = instances.reduce(0.0) { $0 + ($1.observation.quotaNumber("traffic_used_bytes") ?? 0) }
        let total = instances.reduce(0.0) { $0 + ($1.observation.quotaNumber("traffic_total_bytes") ?? 0) }
        let unlimited = instances.count(where: { $0.observation.quota["traffic_unlimited"]?.bool == true })
        return (used, total, unlimited)
    }

    var connectionBanner: String? {
        guard !sourceErrors.isEmpty else { return nil }
        if sourceErrors.count >= max(1, enabledSources.count) {
            return sourceErrors.values.first ?? "无法连接到监控服务"
        }
        return "部分监控服务暂时不可用，当前显示上次缓存数据"
    }

    // MARK: - Refreshing Data

    func refreshIfStale(threshold: TimeInterval = 60) async {
        if let lastRefreshAt, Date.now.timeIntervalSince(lastRefreshAt) < threshold {
            return
        }
        await refreshAll()
    }

    func refreshAll() async {
        let targets = enabledSources
        guard !targets.isEmpty else { return }
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var nextSummaries = summaries
        var nextProviders = providers
        var nextErrors: [UUID: String] = [:]
        var fetchedBySource: [UUID: [MonitoredInstance]] = [:]

        await withTaskGroup(of: (UUID, Result<SourceSnapshot, Error>).self) { group in
            for source in targets {
                let token = tokenStore.token(for: source.id)
                group.addTask {
                    do {
                        let client = try APIClient(baseURL: source.normalizedBaseURL, bearerToken: token)
                        let snapshot = try await client.fetchSnapshot(source: source)
                        return (source.id, .success(snapshot))
                    } catch {
                        return (source.id, .failure(error))
                    }
                }
            }

            for await (sourceID, result) in group {
                switch result {
                case let .success(snapshot):
                    nextSummaries[sourceID] = snapshot.summary
                    nextProviders[sourceID] = snapshot.providers
                    fetchedBySource[sourceID] = snapshot.instances
                case let .failure(error):
                    nextErrors[sourceID] = error.localizedDescription
                }
            }
        }

        let enabledIDs = Set(targets.map(\.id))
        var mergedInstances: [MonitoredInstance] = []
        for source in targets {
            if let fresh = fetchedBySource[source.id] {
                mergedInstances.append(contentsOf: fresh)
            } else {
                // Keep cached instances for sources that temporarily failed.
                let previous = instances.filter { $0.source.id == source.id }
                mergedInstances.append(contentsOf: previous)
            }
        }
        nextSummaries = nextSummaries.filter { enabledIDs.contains($0.key) }
        nextProviders = nextProviders.filter { enabledIDs.contains($0.key) }

        summaries = nextSummaries
        providers = nextProviders
        sourceErrors = nextErrors
        instances = sortedInstances(mergedInstances, by: .custom)
        advanceExpiredResetTimes()

        if !fetchedBySource.isEmpty {
            lastRefreshAt = .now
            defaults.set(lastRefreshAt, forKey: SharedDefaultsKeys.lastRefreshAt)
            persistCachedInstances()
            publishWidgetSnapshot(reloadTimelines: true)
        }
    }

    func refreshAliyunLive() async {
        let targets = enabledSources
        guard !targets.isEmpty, !isRefreshingAliyun else { return }
        isRefreshingAliyun = true
        liveRefreshError = nil
        defer { isRefreshingAliyun = false }

        var errors: [String] = []
        var updatedCount = 0

        for source in targets {
            let token = tokenStore.token(for: source.id)
            do {
                let client = try APIClient(baseURL: source.normalizedBaseURL, bearerToken: token)
                let response = try await client.fetchAliyunLive()
                lastAliyunLiveAt = VPSFormat.date(response.completedAt) ?? .now
                lastAliyunDurationMs = response.durationMs
                let replacements = Dictionary(
                    uniqueKeysWithValues: response.items.map {
                        (MonitoredInstance(source: source, observation: $0).id, MonitoredInstance(source: source, observation: $0))
                    }
                )
                var next = instances.map { existing in
                    replacements[existing.id] ?? existing
                }
                let existingIDs = Set(next.map(\.id))
                for item in replacements.values where !existingIDs.contains(item.id) {
                    next.append(item)
                }
                instances = sortedInstances(next, by: .custom)
                updatedCount += response.items.count
            } catch {
                errors.append("\(source.name)：\(error.localizedDescription)")
            }
        }

        if updatedCount > 0 {
            persistCachedInstances()
            publishWidgetSnapshot(reloadTimelines: true)
        }
        if !errors.isEmpty, updatedCount == 0 {
            liveRefreshError = errors.joined(separator: "\n")
        }
    }

    func fetchHistory(for instance: MonitoredInstance, hours: Int) async throws -> InstanceHistoryResponse {
        let token = tokenStore.token(for: instance.source.id)
        let client = try APIClient(baseURL: instance.source.normalizedBaseURL, bearerToken: token)
        return try await client.fetchHistory(
            provider: instance.observation.provider,
            instanceKey: instance.observation.instanceKey,
            hours: hours
        )
    }

    func fetchRetentionSettings(for source: MonitorSource) async throws -> RetentionSettings {
        let client = try APIClient(baseURL: source.normalizedBaseURL, bearerToken: tokenStore.token(for: source.id))
        return try await client.fetchRetentionSettings()
    }

    func updateRetentionSettings(
        for source: MonitorSource,
        historyDays: Int,
        runDays: Int
    ) async throws -> RetentionSettings {
        let client = try APIClient(baseURL: source.normalizedBaseURL, bearerToken: tokenStore.token(for: source.id))
        return try await client.updateRetentionSettings(
            RetentionSettingsUpdate(historyRetentionDays: historyDays, runRetentionDays: runDays)
        )
    }

    func testConnection(baseURL: String, bearerToken: String?) async throws -> SummaryResponse {
        let client = try APIClient(baseURL: baseURL, bearerToken: bearerToken)
        _ = try await client.fetchHealth()
        return try await client.fetchSummary()
    }

    // MARK: - Source Management

    func bearerToken(for source: MonitorSource) -> String {
        tokenStore.token(for: source.id) ?? ""
    }

    func addSource(name: String, baseURL: String, bearerToken: String?) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = MonitorSource(
            name: trimmedName.isEmpty ? "监控服务" : trimmedName,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            isEnabled: true
        )
        sources.append(source)
        tokenStore.saveToken(bearerToken, for: source.id)
        persistSources()
        recordSourceSyncEntry(source, deletedAt: nil)
        Task { await refreshAll() }
    }

    func updateSource(_ source: MonitorSource, bearerToken: String?) {
        guard let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[index] = source
        tokenStore.saveToken(bearerToken, for: source.id)
        persistSources()
        recordSourceSyncEntry(source, deletedAt: nil)
        Task { await refreshAll() }
    }

    func setSourceEnabled(_ source: MonitorSource, enabled: Bool) {
        guard let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[index].isEnabled = enabled
        persistSources()
        recordSourceSyncEntry(sources[index], deletedAt: nil)
        if !enabled {
            instances.removeAll { $0.source.id == source.id }
            summaries.removeValue(forKey: source.id)
            providers.removeValue(forKey: source.id)
            sourceErrors.removeValue(forKey: source.id)
            persistCachedInstances()
            publishWidgetSnapshot(reloadTimelines: true)
        } else {
            Task { await refreshAll() }
        }
    }

    func deleteSource(_ source: MonitorSource) {
        sources.removeAll { $0.id == source.id }
        tokenStore.deleteToken(for: source.id)
        instances.removeAll { $0.source.id == source.id }
        summaries.removeValue(forKey: source.id)
        providers.removeValue(forKey: source.id)
        sourceErrors.removeValue(forKey: source.id)
        persistSources()
        persistCachedInstances()
        recordSourceSyncEntry(source, deletedAt: .now)
        publishWidgetSnapshot(reloadTimelines: true)
    }

    // MARK: - Preferences (Alias, Country, Reset Time, Order)

    func alias(for instance: MonitoredInstance) -> String? {
        if let exact = instanceAliases[instance.id], !exact.isEmpty {
            return exact
        }
        return matchingSyncedPreferenceValue(for: instance, in: instanceAliases)
    }

    func displayName(for instance: MonitoredInstance) -> String {
        alias(for: instance) ?? instance.observation.displayName
    }

    func setAlias(_ value: String?, for instance: MonitoredInstance) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            instanceAliases.removeValue(forKey: instance.id)
        } else {
            instanceAliases[instance.id] = trimmed
        }
        persistPreferenceValues()
        recordPreferenceSyncEntry(for: instance.id)
        publishWidgetSnapshot(reloadTimelines: true)
    }

    func effectiveCountryCode(for instance: MonitoredInstance) -> String? {
        if let override = countryOverrides[instance.id] {
            return override
        }
        if clearedCountryOverrideIDs.contains(instance.id) {
            return nil
        }
        if let synced = matchingSyncedPreferenceValue(for: instance, in: countryOverrides) {
            return synced
        }
        return CountryCatalog.apiCountryCode(for: instance.observation)
    }

    func setCountryOverride(_ code: String?, for instance: MonitoredInstance) {
        if let code, !code.isEmpty {
            countryOverrides[instance.id] = code.uppercased()
            clearedCountryOverrideIDs.remove(instance.id)
        } else {
            countryOverrides.removeValue(forKey: instance.id)
            clearedCountryOverrideIDs.insert(instance.id)
        }
        persistPreferenceValues()
        recordPreferenceSyncEntry(for: instance.id)
        publishWidgetSnapshot(reloadTimelines: true)
    }

    func manualResetTime(for instance: MonitoredInstance) -> Date? {
        manualResetTimes[instance.id] ?? matchingSyncedPreferenceValue(for: instance, in: manualResetTimes)
    }

    func isAutoAdvanceEnabled(for instance: MonitoredInstance) -> Bool {
        autoAdvanceResetTimeIDs.contains(instance.id)
    }

    func effectiveResetTime(for instance: MonitoredInstance) -> Date? {
        if let manual = manualResetTime(for: instance) {
            return manual
        }
        return VPSFormat.date(instance.observation.quota["traffic_reset_at"]?.string)
    }

    func setManualResetTime(_ date: Date?, autoAdvance: Bool, for instance: MonitoredInstance) {
        if let date {
            manualResetTimes[instance.id] = date
            if autoAdvance {
                autoAdvanceResetTimeIDs.insert(instance.id)
                resetDayAnchors[instance.id] = Calendar.current.component(.day, from: date)
            } else {
                autoAdvanceResetTimeIDs.remove(instance.id)
                resetDayAnchors.removeValue(forKey: instance.id)
            }
            advanceExpiredResetTimes()
        } else {
            manualResetTimes.removeValue(forKey: instance.id)
            autoAdvanceResetTimeIDs.remove(instance.id)
            resetDayAnchors.removeValue(forKey: instance.id)
        }
        persistPreferenceValues()
        recordPreferenceSyncEntry(for: instance.id)
        publishWidgetSnapshot(reloadTimelines: true)
    }

    func sortedInstances(_ list: [MonitoredInstance], by option: ServerSortOption) -> [MonitoredInstance] {
        switch option {
        case .custom:
            let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
            return list.sorted { lhs, rhs in
                let leftRank = rank[lhs.id] ?? fallbackOrderRank(for: lhs, in: rank) ?? Int.max
                let rightRank = rank[rhs.id] ?? fallbackOrderRank(for: rhs, in: rank) ?? Int.max
                if leftRank != rightRank { return leftRank < rightRank }
                return displayName(for: lhs).localizedStandardCompare(displayName(for: rhs)) == .orderedAscending
            }
        case .trafficDesc:
            return list.sorted { lhs, rhs in
                let lp = lhs.observation.trafficPercent ?? -1
                let rp = rhs.observation.trafficPercent ?? -1
                if lp != rp { return lp > rp }
                return displayName(for: lhs).localizedStandardCompare(displayName(for: rhs)) == .orderedAscending
            }
        case .state:
            func weight(_ state: ServerState) -> Int {
                switch state {
                case .offline: 0
                case .transitional: 1
                case .unknown: 2
                case .online: 3
                }
            }
            return list.sorted { lhs, rhs in
                let lw = weight(lhs.observation.normalizedState)
                let rw = weight(rhs.observation.normalizedState)
                if lw != rw { return lw < rw }
                return displayName(for: lhs).localizedStandardCompare(displayName(for: rhs)) == .orderedAscending
            }
        case .name:
            return list.sorted {
                displayName(for: $0).localizedStandardCompare(displayName(for: $1)) == .orderedAscending
            }
        }
    }

    func moveInstances(from sourceOffsets: IndexSet, to destination: Int) {
        var current = instances
        current.move(fromOffsets: sourceOffsets, toOffset: destination)
        commitInstanceOrder(current)
    }

    func commitInstanceOrder(_ ordered: [MonitoredInstance]) {
        instances = ordered
        order = ordered.map(\.id)
        defaults.set(order, forKey: SharedDefaultsKeys.instanceOrder)
        syncSnapshot.order = order
        syncSnapshot.orderUpdatedAt = .now
        persistSyncSnapshot()
        scheduleCloudSyncAfterLocalChange()
        publishWidgetSnapshot(reloadTimelines: true)
    }

    // MARK: - WidgetKit Snapshot Bridge

    /// Fetches current data, hands it to the widgets and reports the outcome in `widgetUpdate`.
    func updateWidgetsNow() async {
        guard widgetUpdate != .updating else { return }
        widgetUpdate = .updating

        guard !enabledSources.isEmpty else {
            widgetUpdate = .failed("没有已启用的监控服务，无法获取数据")
            return
        }
        // A refresh may already be running; let it finish rather than skipping ours.
        while isRefreshing {
            try? await Task.sleep(for: .milliseconds(100))
        }
        await refreshAll()
        publishWidgetSnapshot(reloadTimelines: true)

        if let connectionBanner {
            let reason = connectionBanner.trimmingCharacters(in: CharacterSet(charactersIn: "。. "))
            widgetUpdate = .failed("\(reason)。小组件仍显示上次的数据")
            return
        }
        switch await installedWidgetCount() {
        case 0:
            widgetUpdate = .updated("数据已更新，但还没有添加小组件。长按桌面空白处即可添加")
        case let count?:
            widgetUpdate = .updated("已更新 \(count) 个小组件，共 \(totalCount) 台 VPS · \(Date.now.formatted(date: .omitted, time: .standard))")
        case nil:
            widgetUpdate = .updated("已更新，共 \(totalCount) 台 VPS · \(Date.now.formatted(date: .omitted, time: .standard))")
        }
    }

    private func installedWidgetCount() async -> Int? {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                continuation.resume(returning: try? result.get().count)
            }
        }
    }

    func publishWidgetSnapshot(reloadTimelines: Bool) {
        let summary = trafficSummary
        let previous = WidgetSnapshotCache.load(defaults: defaults)
        // Provider status is not cached, so right after launch keep the counts from the last refresh.
        let provSummary = providers.isEmpty
            ? (ok: previous?.providersOk ?? 0, total: previous?.providersTotal ?? 0)
            : providersSummary
        let items = instances.map { instance in
            WidgetInstanceItem(
                id: instance.id,
                provider: instance.observation.provider,
                instanceKey: instance.observation.instanceKey,
                displayName: displayName(for: instance),
                providerDisplayName: instance.observation.providerDisplayName,
                countryCode: effectiveCountryCode(for: instance),
                state: instance.observation.normalizedState,
                trafficUsedBytes: instance.observation.quotaNumber("traffic_used_bytes"),
                trafficTotalBytes: instance.observation.quotaNumber("traffic_total_bytes"),
                trafficUnlimited: instance.observation.quota["traffic_unlimited"]?.bool == true,
                trafficResetAt: effectiveResetTime(for: instance),
                cpuPercent: instance.observation.metric("cpu_percent"),
                memoryPercent: instance.observation.memoryPercent,
                observedAt: VPSFormat.date(instance.observation.observedAt)
            )
        }
        let snapshot = WidgetSnapshot(
            generatedAt: lastRefreshAt ?? .distantPast,
            providersOk: provSummary.ok,
            providersTotal: provSummary.total,
            instancesOnline: onlineCount,
            instancesTotal: totalCount,
            instancesUnlimitedTraffic: summary.unlimited,
            trafficUsedBytes: summary.used,
            trafficTotalBytes: summary.total,
            items: items
        )
        WidgetSnapshotCache.save(snapshot, defaults: defaults)
        if reloadTimelines {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - CloudKit Sync (Shared Container with macOS)

    func startCloudSyncLoopIfEnabled() {
        guard cloudSyncEnabled, cloudSyncLoopTask == nil else { return }
        startNetworkMonitor()
        cloudSyncLoopTask = Task { [weak self] in
            guard let self else { return }
            await self.syncCloudPreferencesNow()
        }
    }

    func setCloudSyncEnabled(_ enabled: Bool) {
        guard cloudSyncEnabled != enabled else { return }
        cloudSyncEnabled = enabled
        defaults.set(enabled, forKey: SharedDefaultsKeys.cloudSyncEnabled)
        if enabled {
            cloudSyncStatus = .waitingForNetwork
            startCloudSyncLoopIfEnabled()
        } else {
            cloudSyncLoopTask?.cancel()
            cloudSyncLoopTask = nil
            cloudSyncDebounceTask?.cancel()
            cloudSyncDebounceTask = nil
            networkMonitor?.cancel()
            networkMonitor = nil
            cloudSyncStatus = .disabled
        }
    }

    func syncCloudPreferencesNow() async {
        guard cloudSyncEnabled else {
            cloudSyncStatus = .disabled
            return
        }
        guard networkIsAvailable else {
            cloudSyncStatus = .waitingForNetwork
            return
        }
        cloudSyncStatus = .syncing
        do {
            let merged = try await cloudSyncService.sync(local: syncSnapshot)
            applyMergedCloudSnapshot(merged)
            let now = Date()
            lastCloudSyncAt = now
            defaults.set(now, forKey: SharedDefaultsKeys.lastCloudSyncAt)
            cloudSyncSummary = merged.summary
            cloudSyncStatus = .synced(now)
            publishWidgetSnapshot(reloadTimelines: true)
        } catch let error as CloudSyncError {
            switch error {
            case .networkUnavailable:
                cloudSyncStatus = .waitingForNetwork
            case let .accountUnavailable(message):
                cloudSyncStatus = .unavailable(message)
            default:
                cloudSyncStatus = .failed(error.localizedDescription)
            }
        } catch {
            cloudSyncStatus = .failed(error.localizedDescription)
        }
    }

    private func applyMergedCloudSnapshot(_ result: CloudSyncMergeResult) {
        isApplyingCloudSync = true
        defer { isApplyingCloudSync = false }

        syncSnapshot = result.snapshot
        // Only pull non-loopback HTTPS sources on iOS so macOS's localhost SSH tunnel isn't imported.
        let remoteCloudSources = result.snapshot.sources
            .filter { !$0.isDeleted }
            .map { $0.source() }
            .filter { !$0.isLoopback && $0.id != MonitorSource.localTunnelID }

        if !remoteCloudSources.isEmpty {
            var byKey = Dictionary(uniqueKeysWithValues: sources.map { ($0.syncKey, $0) })
            for remote in remoteCloudSources {
                byKey[remote.syncKey] = remote
            }
            sources = byKey.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            persistSources()
        }

        var nextAliases: [String: String] = [:]
        var nextCountries: [String: String] = [:]
        var nextCleared: Set<String> = []
        var nextResetTimes: [String: Date] = [:]
        var nextAnchors: [String: Int] = [:]
        var nextAutoAdvance: Set<String> = []

        for entry in result.snapshot.preferences {
            if let alias = entry.alias, !alias.isEmpty { nextAliases[entry.id] = alias }
            if let country = entry.countryOverride, !country.isEmpty { nextCountries[entry.id] = country }
            if entry.countryOverrideCleared { nextCleared.insert(entry.id) }
            if let reset = entry.manualResetTime { nextResetTimes[entry.id] = reset }
            if let anchor = entry.resetDayAnchor { nextAnchors[entry.id] = anchor }
            if entry.autoAdvance { nextAutoAdvance.insert(entry.id) }
        }

        instanceAliases = nextAliases
        countryOverrides = nextCountries
        clearedCountryOverrideIDs = nextCleared
        manualResetTimes = nextResetTimes
        resetDayAnchors = nextAnchors
        autoAdvanceResetTimeIDs = nextAutoAdvance
        order = result.snapshot.order
        instances = sortedInstances(instances, by: .custom)
        advanceExpiredResetTimes()
        persistPreferenceValues()
        persistSyncSnapshot()
    }

    // MARK: - Private Helpers

    private func matchingSyncedPreferenceValue<T>(
        for instance: MonitoredInstance,
        in dictionary: [String: T]
    ) -> T? {
        let suffix = "|\(instance.providerInstanceKey)"
        for (key, value) in dictionary where key.hasSuffix(suffix) {
            return value
        }
        return nil
    }

    private func fallbackOrderRank(for instance: MonitoredInstance, in rank: [String: Int]) -> Int? {
        let suffix = "|\(instance.providerInstanceKey)"
        for (key, index) in rank where key.hasSuffix(suffix) {
            return index
        }
        return nil
    }

    private func advanceExpiredResetTimes(now: Date = .now) {
        let calendar = Calendar.current
        var changed = false
        for id in autoAdvanceResetTimeIDs {
            guard var date = manualResetTimes[id], date <= now else { continue }
            let anchorDay = resetDayAnchors[id] ?? calendar.component(.day, from: date)
            let timeParts = calendar.dateComponents([.hour, .minute, .second], from: date)
            var guardCount = 0
            while date <= now, guardCount < 120 {
                guardCount += 1
                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: date),
                      let range = calendar.range(of: .day, in: .month, for: nextMonth) else { break }
                var comps = calendar.dateComponents([.year, .month], from: nextMonth)
                comps.day = min(anchorDay, range.upperBound - 1)
                comps.hour = timeParts.hour
                comps.minute = timeParts.minute
                comps.second = timeParts.second
                guard let candidate = calendar.date(from: comps) else { break }
                date = candidate
            }
            manualResetTimes[id] = date
            changed = true
        }
        if changed {
            persistPreferenceValues()
        }
    }

    private func recordSourceSyncEntry(_ source: MonitorSource, deletedAt: Date?) {
        guard !isApplyingCloudSync else { return }
        let entry = CloudSyncSourceEntry(
            key: source.syncKey,
            id: source.id,
            name: source.name,
            baseURL: source.normalizedBaseURL,
            isEnabled: source.isEnabled,
            updatedAt: .now,
            deletedAt: deletedAt
        )
        syncSnapshot.sources.removeAll { $0.key == entry.key }
        syncSnapshot.sources.append(entry)
        persistSyncSnapshot()
        scheduleCloudSyncAfterLocalChange()
    }

    private func recordPreferenceSyncEntry(for id: String) {
        guard !isApplyingCloudSync else { return }
        let entry = CloudSyncPreferenceEntry(
            id: id,
            alias: instanceAliases[id],
            countryOverride: countryOverrides[id],
            manualResetTime: manualResetTimes[id],
            resetDayAnchor: resetDayAnchors[id],
            autoAdvance: autoAdvanceResetTimeIDs.contains(id),
            updatedAt: .now,
            countryOverrideCleared: clearedCountryOverrideIDs.contains(id) && countryOverrides[id] == nil
        )
        syncSnapshot.preferences.removeAll { $0.id == id }
        syncSnapshot.preferences.append(entry)
        persistSyncSnapshot()
        scheduleCloudSyncAfterLocalChange()
    }

    private func scheduleCloudSyncAfterLocalChange() {
        guard cloudSyncEnabled, !isApplyingCloudSync else { return }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.syncCloudPreferencesNow()
        }
    }

    private func startNetworkMonitor() {
        guard networkMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasUnavailable = !self.networkIsAvailable
                self.networkIsAvailable = available
                if available, wasUnavailable, self.cloudSyncEnabled {
                    await self.syncCloudPreferencesNow()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.lampardrodgers.vpsmonitor.ios.network"))
        networkMonitor = monitor
    }

    private func persistSources() {
        if let data = try? JSONEncoder.vpsMonitor.encode(sources) {
            defaults.set(data, forKey: SharedDefaultsKeys.sources)
        }
    }

    private func persistCachedInstances() {
        if let data = try? JSONEncoder.vpsMonitor.encode(instances) {
            defaults.set(data, forKey: SharedDefaultsKeys.cachedInstances)
        }
    }

    private func persistPreferenceValues() {
        defaults.set(order, forKey: SharedDefaultsKeys.instanceOrder)
        if let data = try? JSONEncoder.vpsMonitor.encode(instanceAliases) {
            defaults.set(data, forKey: SharedDefaultsKeys.aliases)
        }
        if let data = try? JSONEncoder.vpsMonitor.encode(countryOverrides) {
            defaults.set(data, forKey: SharedDefaultsKeys.countryOverrides)
        }
        defaults.set(Array(clearedCountryOverrideIDs), forKey: SharedDefaultsKeys.clearedCountryOverrides)
        if let data = try? JSONEncoder.vpsMonitor.encode(manualResetTimes) {
            defaults.set(data, forKey: SharedDefaultsKeys.manualResetTimes)
        }
        if let data = try? JSONEncoder.vpsMonitor.encode(resetDayAnchors) {
            defaults.set(data, forKey: SharedDefaultsKeys.resetDayAnchors)
        }
        defaults.set(Array(autoAdvanceResetTimeIDs), forKey: SharedDefaultsKeys.autoAdvanceResetTimes)
    }

    private func persistSyncSnapshot() {
        if let data = try? Self.syncEncoder.encode(syncSnapshot) {
            defaults.set(data, forKey: SharedDefaultsKeys.syncSnapshot)
        }
    }
}
