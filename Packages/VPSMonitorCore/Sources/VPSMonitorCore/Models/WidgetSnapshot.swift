import Foundation

public enum WidgetSortMode: String, Codable, CaseIterable, Hashable, Sendable {
    case highestTraffic
    case customOrder

    public var title: String {
        switch self {
        case .highestTraffic: "流量占比最高"
        case .customOrder: "App 自定义顺序"
        }
    }
}

public enum WidgetHeaderTrafficScope: String, Codable, CaseIterable, Hashable, Sendable {
    case allVPS
    case displayedVPS

    public var title: String {
        switch self {
        case .allVPS: "全部 VPS 总流量"
        case .displayedVPS: "当前展示 VPS 流量"
        }
    }

    public var shortTitle: String {
        switch self {
        case .allVPS: "全部总流量"
        case .displayedVPS: "展示节点流量"
        }
    }
}

public struct WidgetInstanceItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let provider: String
    public let instanceKey: String
    public let displayName: String
    public let providerDisplayName: String
    public let countryCode: String?
    public let state: ServerState
    public let trafficUsedBytes: Double?
    public let trafficTotalBytes: Double?
    public let trafficUnlimited: Bool
    public let trafficResetAt: Date?
    public let cpuPercent: Double?
    public let memoryPercent: Double?
    public let observedAt: Date?

    public init(
        id: String,
        provider: String,
        instanceKey: String,
        displayName: String,
        providerDisplayName: String,
        countryCode: String? = nil,
        state: ServerState,
        trafficUsedBytes: Double? = nil,
        trafficTotalBytes: Double? = nil,
        trafficUnlimited: Bool = false,
        trafficResetAt: Date? = nil,
        cpuPercent: Double? = nil,
        memoryPercent: Double? = nil,
        observedAt: Date? = nil
    ) {
        self.id = id
        self.provider = provider
        self.instanceKey = instanceKey
        self.displayName = displayName
        self.providerDisplayName = providerDisplayName
        self.countryCode = countryCode
        self.state = state
        self.trafficUsedBytes = trafficUsedBytes
        self.trafficTotalBytes = trafficTotalBytes
        self.trafficUnlimited = trafficUnlimited
        self.trafficResetAt = trafficResetAt
        self.cpuPercent = cpuPercent
        self.memoryPercent = memoryPercent
        self.observedAt = observedAt
    }

    public var trafficPercent: Double? {
        guard !trafficUnlimited,
              let used = trafficUsedBytes,
              let total = trafficTotalBytes,
              total > 0 else {
            return nil
        }
        return min(100, max(0, used / total * 100))
    }

    public var flag: String {
        countryCode.map(CountryCatalog.flag(for:)) ?? ""
    }
}

/// Compact snapshot shared between the iOS app and WidgetKit extension via App Group.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public let generatedAt: Date
    public let providersOk: Int
    public let providersTotal: Int
    public let instancesOnline: Int
    public let instancesTotal: Int
    public let instancesUnlimitedTraffic: Int
    public let trafficUsedBytes: Double
    public let trafficTotalBytes: Double
    public let items: [WidgetInstanceItem]

    public init(
        generatedAt: Date,
        providersOk: Int,
        providersTotal: Int,
        instancesOnline: Int,
        instancesTotal: Int,
        instancesUnlimitedTraffic: Int,
        trafficUsedBytes: Double,
        trafficTotalBytes: Double,
        items: [WidgetInstanceItem]
    ) {
        self.generatedAt = generatedAt
        self.providersOk = providersOk
        self.providersTotal = providersTotal
        self.instancesOnline = instancesOnline
        self.instancesTotal = instancesTotal
        self.instancesUnlimitedTraffic = instancesUnlimitedTraffic
        self.trafficUsedBytes = trafficUsedBytes
        self.trafficTotalBytes = trafficTotalBytes
        self.items = items
    }

    public var overallTrafficPercent: Double? {
        guard trafficTotalBytes > 0 else { return nil }
        return min(100, max(0, trafficUsedBytes / trafficTotalBytes * 100))
    }

    /// Resolves the ordered list of VPS instances to render in a widget.
    /// - When `selectedIDs` is non-empty:
    ///   - If `onlyShowSelected` is `true`, returns ONLY those selected instances in selection order.
    ///   - If `onlyShowSelected` is `false`, places selected instances first and fills the rest using `mode`.
    public func sortedItems(
        mode: WidgetSortMode,
        selectedIDs: [String] = [],
        onlyShowSelected: Bool = false
    ) -> [WidgetInstanceItem] {
        let baseOrdered: [WidgetInstanceItem]
        switch mode {
        case .customOrder:
            baseOrdered = items
        case .highestTraffic:
            baseOrdered = items.sorted { lhs, rhs in
                let lp = lhs.trafficPercent ?? -1
                let rp = rhs.trafficPercent ?? -1
                if lp != rp { return lp > rp }
                let lu = lhs.trafficUsedBytes ?? -1
                let ru = rhs.trafficUsedBytes ?? -1
                if lu != ru { return lu > ru }
                return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
            }
        }

        let cleanedIDs = selectedIDs.filter { !$0.isEmpty }
        guard !cleanedIDs.isEmpty else {
            return baseOrdered
        }

        var chosen: [WidgetInstanceItem] = []
        var chosenIDSet: Set<String> = []
        for targetID in cleanedIDs {
            if let match = items.first(where: { $0.id == targetID || $0.instanceKey == targetID }),
               chosenIDSet.insert(match.id).inserted {
                chosen.append(match)
            }
        }

        if onlyShowSelected, !chosen.isEmpty {
            return chosen
        }
        let remainder = baseOrdered.filter { !chosenIDSet.contains($0.id) }
        return chosen + remainder
    }

    public func sortedItems(mode: WidgetSortMode, pinnedID: String?) -> [WidgetInstanceItem] {
        sortedItems(mode: mode, selectedIDs: pinnedID.map { [$0] } ?? [], onlyShowSelected: false)
    }

    /// Real but empty snapshot, for when there is nothing to show yet.
    public static let empty = WidgetSnapshot(
        generatedAt: .distantPast,
        providersOk: 0,
        providersTotal: 0,
        instancesOnline: 0,
        instancesTotal: 0,
        instancesUnlimitedTraffic: 0,
        trafficUsedBytes: 0,
        trafficTotalBytes: 0,
        items: []
    )

    /// Sample data, only for the widget gallery before the app has any data of its own.
    /// Holds enough items to fill every widget size.
    public static let placeholder: WidgetSnapshot = {
        let samples: [(name: String, country: String, usedGB: Double, totalGB: Double)] = [
            ("Los Angeles", "US", 780, 2_000),
            ("Tokyo", "JP", 1_240, 4_000),
            ("San Jose", "US", 2_400, 12_000),
            ("Frankfurt", "DE", 860, 1_000),
            ("London", "GB", 340, 2_000),
            ("Singapore", "SG", 610, 1_000),
            ("Hong Kong", "HK", 190, 500),
            ("Seoul", "KR", 420, 1_500),
            ("Amsterdam", "NL", 95, 3_000),
            ("Sydney", "AU", 260, 1_000)
        ]
        let gigabyte = 1_073_741_824.0
        let items = samples.enumerated().map { index, sample in
            WidgetInstanceItem(
                id: "placeholder-\(index)",
                provider: "sample",
                instanceKey: "sample-\(index)",
                displayName: sample.name,
                providerDisplayName: "示例",
                countryCode: sample.country,
                state: .online,
                trafficUsedBytes: sample.usedGB * gigabyte,
                trafficTotalBytes: sample.totalGB * gigabyte,
                trafficResetAt: Calendar.current.date(byAdding: .day, value: 5 + index * 2, to: .now),
                observedAt: .now
            )
        }
        return WidgetSnapshot(
            generatedAt: .now,
            providersOk: 4,
            providersTotal: 4,
            instancesOnline: items.count,
            instancesTotal: items.count,
            instancesUnlimitedTraffic: 0,
            trafficUsedBytes: items.reduce(0) { $0 + ($1.trafficUsedBytes ?? 0) },
            trafficTotalBytes: items.reduce(0) { $0 + ($1.trafficTotalBytes ?? 0) },
            items: items
        )
    }()
}

/// Optional server-side compact endpoint payload (`GET /api/v1/widget`), with graceful fallback
/// in `APIClient` when talking to an older `vpsmonitor-api` version.
public struct WidgetAPIResponse: Codable, Hashable, Sendable {
    public let generatedAt: String
    public let providersOk: Int
    public let providersTotal: Int
    public let instancesOnline: Int
    public let instancesTotal: Int
    public let instancesUnlimitedTraffic: Int
    public let trafficUsedBytes: Double
    public let trafficTotalBytes: Double
    public let items: [InstanceObservation]
}
