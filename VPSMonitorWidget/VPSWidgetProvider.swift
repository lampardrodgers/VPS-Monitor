import Foundation
import VPSMonitorCore
import WidgetKit

struct VPSWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let sortMode: WidgetSortMode
    let selectedIDs: [String]
    let onlyShowSelected: Bool
    let headerTrafficScope: WidgetHeaderTrafficScope
    let isConfigured: Bool
    let isOfflineFallback: Bool
}

struct VPSWidgetTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> VPSWidgetEntry {
        VPSWidgetEntry(
            date: .now,
            snapshot: .placeholder,
            sortMode: .highestTraffic,
            selectedIDs: [],
            onlyShowSelected: false,
            headerTrafficScope: .allVPS,
            isConfigured: true,
            isOfflineFallback: false
        )
    }

    func snapshot(for configuration: VPSWidgetConfigurationIntent, in context: Context) async -> VPSWidgetEntry {
        if context.isPreview {
            return placeholder(in: context)
        }
        let cached = WidgetSnapshotCache.load() ?? .placeholder
        let selectedIDs = configuration.selectedInstances?.map(\.id) ?? []
        return VPSWidgetEntry(
            date: .now,
            snapshot: cached,
            sortMode: configuration.sortMode.coreMode,
            selectedIDs: selectedIDs,
            onlyShowSelected: configuration.onlyShowSelected,
            headerTrafficScope: configuration.headerTrafficScope.coreScope,
            isConfigured: !loadEnabledSources().isEmpty || WidgetSnapshotCache.load() != nil,
            isOfflineFallback: false
        )
    }

    func timeline(for configuration: VPSWidgetConfigurationIntent, in context: Context) async -> Timeline<VPSWidgetEntry> {
        let now = Date.now
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        let sources = loadEnabledSources()
        let selectedIDs = configuration.selectedInstances?.map(\.id) ?? []
        let scope = configuration.headerTrafficScope.coreScope

        if sources.isEmpty {
            let cached = WidgetSnapshotCache.load()
            let entry = VPSWidgetEntry(
                date: now,
                snapshot: cached ?? .placeholder,
                sortMode: configuration.sortMode.coreMode,
                selectedIDs: selectedIDs,
                onlyShowSelected: configuration.onlyShowSelected,
                headerTrafficScope: scope,
                isConfigured: cached != nil,
                isOfflineFallback: false
            )
            return Timeline(entries: [entry], policy: .after(nextRefresh))
        }

        if let fresh = await fetchFreshSnapshot(from: sources) {
            WidgetSnapshotCache.save(fresh)
            let entry = VPSWidgetEntry(
                date: now,
                snapshot: fresh,
                sortMode: configuration.sortMode.coreMode,
                selectedIDs: selectedIDs,
                onlyShowSelected: configuration.onlyShowSelected,
                headerTrafficScope: scope,
                isConfigured: true,
                isOfflineFallback: false
            )
            return Timeline(entries: [entry], policy: .after(nextRefresh))
        }

        let fallback = WidgetSnapshotCache.load() ?? .placeholder
        let entry = VPSWidgetEntry(
            date: now,
            snapshot: fallback,
            sortMode: configuration.sortMode.coreMode,
            selectedIDs: selectedIDs,
            onlyShowSelected: configuration.onlyShowSelected,
            headerTrafficScope: scope,
            isConfigured: true,
            isOfflineFallback: true
        )
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func loadEnabledSources() -> [MonitorSource] {
        let defaults = SharedAppIdentifiers.sharedDefaults
        guard let data = defaults.data(forKey: SharedDefaultsKeys.sources),
              let decoded = try? JSONDecoder.vpsMonitor.decode([MonitorSource].self, from: data) else {
            return []
        }
        #if targetEnvironment(simulator)
        return decoded.filter(\.isEnabled)
        #else
        return decoded.filter { $0.isEnabled && !$0.isLoopback }
        #endif
    }

    private func fetchFreshSnapshot(from sources: [MonitorSource]) async -> WidgetSnapshot? {
        let defaults = SharedAppIdentifiers.sharedDefaults
        let aliases = (defaults.data(forKey: SharedDefaultsKeys.aliases)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: String].self, from: $0) }) ?? [:]
        let countries = (defaults.data(forKey: SharedDefaultsKeys.countryOverrides)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: String].self, from: $0) }) ?? [:]
        let manualResets = (defaults.data(forKey: SharedDefaultsKeys.manualResetTimes)
            .flatMap { try? JSONDecoder.vpsMonitor.decode([String: Date].self, from: $0) }) ?? [:]
        let order = defaults.stringArray(forKey: SharedDefaultsKeys.instanceOrder) ?? []
        let tokenStore = KeychainTokenStore.shared

        var totalProvidersOk = 0
        var totalProviders = 0
        var totalOnline = 0
        var totalInstances = 0
        var totalUnlimited = 0
        var totalUsedBytes = 0.0
        var totalQuotaBytes = 0.0
        var collected: [MonitoredInstance] = []
        var succeeded = 0

        for source in sources {
            let token = tokenStore.token(for: source.id)
            guard let client = try? APIClient(baseURL: source.normalizedBaseURL, bearerToken: token) else {
                continue
            }
            if let (summary, instances) = try? await client.fetchWidgetData(source: source) {
                succeeded += 1
                totalProvidersOk += summary.providersOk
                totalProviders += summary.providersTotal
                totalOnline += summary.instancesOnline
                totalInstances += summary.instancesTotal
                totalUnlimited += summary.instancesUnlimitedTraffic
                totalUsedBytes += summary.trafficUsedBytes
                totalQuotaBytes += summary.trafficTotalBytes
                collected.append(contentsOf: instances)
            }
        }

        guard succeeded > 0 else { return nil }

        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let orderedInstances = collected.sorted { lhs, rhs in
            let lRank = rank[lhs.id] ?? Int.max
            let rRank = rank[rhs.id] ?? Int.max
            if lRank != rRank { return lRank < rRank }
            return lhs.observation.displayName.localizedStandardCompare(rhs.observation.displayName) == .orderedAscending
        }

        let items = orderedInstances.map { instance -> WidgetInstanceItem in
            let obs = instance.observation
            let displayName = aliases[instance.id]
                ?? matchSuffix(instance.providerInstanceKey, in: aliases)
                ?? obs.displayName
            let country = countries[instance.id]
                ?? matchSuffix(instance.providerInstanceKey, in: countries)
                ?? CountryCatalog.apiCountryCode(for: obs)
            let reset = manualResets[instance.id]
                ?? matchSuffix(instance.providerInstanceKey, in: manualResets)
                ?? VPSFormat.date(obs.quota["traffic_reset_at"]?.string)

            return WidgetInstanceItem(
                id: instance.id,
                provider: obs.provider,
                instanceKey: obs.instanceKey,
                displayName: displayName,
                providerDisplayName: obs.providerDisplayName,
                countryCode: country,
                state: obs.normalizedState,
                trafficUsedBytes: obs.quotaNumber("traffic_used_bytes"),
                trafficTotalBytes: obs.quotaNumber("traffic_total_bytes"),
                trafficUnlimited: obs.quota["traffic_unlimited"]?.bool == true,
                trafficResetAt: reset,
                cpuPercent: obs.metric("cpu_percent"),
                memoryPercent: obs.memoryPercent,
                observedAt: VPSFormat.date(obs.observedAt)
            )
        }

        return WidgetSnapshot(
            generatedAt: .now,
            providersOk: totalProvidersOk,
            providersTotal: totalProviders,
            instancesOnline: totalOnline,
            instancesTotal: totalInstances,
            instancesUnlimitedTraffic: totalUnlimited,
            trafficUsedBytes: totalUsedBytes,
            trafficTotalBytes: totalQuotaBytes,
            items: items
        )
    }

    private func matchSuffix<T>(_ providerInstanceKey: String, in map: [String: T]) -> T? {
        let suffix = "|\(providerInstanceKey)"
        for (key, value) in map where key.hasSuffix(suffix) {
            return value
        }
        return nil
    }
}
