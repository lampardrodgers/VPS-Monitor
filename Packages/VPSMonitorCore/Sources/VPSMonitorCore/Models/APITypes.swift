import Foundation

public enum JSONValue: Codable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .bool(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    public var number: Double? {
        switch self {
        case let .number(value): value
        case let .string(value): Double(value)
        default: nil
        }
    }

    public var string: String? {
        switch self {
        case let .string(value): value
        case let .number(value): String(value)
        case let .bool(value): value ? "true" : "false"
        default: nil
        }
    }

    public var bool: Bool? {
        switch self {
        case let .bool(value): value
        case let .string(value): Bool(value)
        default: nil
        }
    }
}

public struct HealthResponse: Codable, Hashable, Sendable {
    public let status: String
    public let database: String
    public let latestObservationAt: String?

    public init(status: String, database: String, latestObservationAt: String? = nil) {
        self.status = status
        self.database = database
        self.latestObservationAt = latestObservationAt
    }
}

public struct SummaryResponse: Codable, Hashable, Sendable {
    public let generatedAt: String
    public let providersTotal: Int
    public let providersOk: Int
    public let instancesTotal: Int
    public let instancesOnline: Int
    public let instancesUnlimitedTraffic: Int
    public let trafficUsedBytes: Double
    public let trafficTotalBytes: Double

    public init(
        generatedAt: String,
        providersTotal: Int,
        providersOk: Int,
        instancesTotal: Int,
        instancesOnline: Int,
        instancesUnlimitedTraffic: Int,
        trafficUsedBytes: Double,
        trafficTotalBytes: Double
    ) {
        self.generatedAt = generatedAt
        self.providersTotal = providersTotal
        self.providersOk = providersOk
        self.instancesTotal = instancesTotal
        self.instancesOnline = instancesOnline
        self.instancesUnlimitedTraffic = instancesUnlimitedTraffic
        self.trafficUsedBytes = trafficUsedBytes
        self.trafficTotalBytes = trafficTotalBytes
    }
}

public struct RetentionSettings: Codable, Hashable, Sendable {
    public let historyRetentionDays: Int
    public let runRetentionDays: Int
    public let updatedAt: String?

    public init(historyRetentionDays: Int, runRetentionDays: Int, updatedAt: String? = nil) {
        self.historyRetentionDays = historyRetentionDays
        self.runRetentionDays = runRetentionDays
        self.updatedAt = updatedAt
    }
}

public struct RetentionSettingsUpdate: Codable, Hashable, Sendable {
    public let historyRetentionDays: Int
    public let runRetentionDays: Int

    public init(historyRetentionDays: Int, runRetentionDays: Int) {
        self.historyRetentionDays = historyRetentionDays
        self.runRetentionDays = runRetentionDays
    }
}

public struct ProviderStatus: Codable, Hashable, Sendable, Identifiable {
    public let provider: String
    public let ok: Bool
    public let instanceCount: Int
    public let lastCollectedAt: String?
    public let lastError: String?

    public var id: String { provider }

    public init(
        provider: String,
        ok: Bool,
        instanceCount: Int,
        lastCollectedAt: String? = nil,
        lastError: String? = nil
    ) {
        self.provider = provider
        self.ok = ok
        self.instanceCount = instanceCount
        self.lastCollectedAt = lastCollectedAt
        self.lastError = lastError
    }
}

public struct ProviderListResponse: Codable, Hashable, Sendable {
    public let items: [ProviderStatus]

    public init(items: [ProviderStatus]) {
        self.items = items
    }
}

public struct InstanceObservation: Codable, Hashable, Sendable {
    public let provider: String
    public let instanceKey: String
    public let displayName: String
    public let observedAt: String
    public let status: String?
    public let metrics: [String: JSONValue]
    public let quota: [String: JSONValue]
    public let metadata: [String: JSONValue]
    public var countryCode: String?
    public var country: String?

    public init(
        provider: String,
        instanceKey: String,
        displayName: String,
        observedAt: String,
        status: String? = nil,
        metrics: [String: JSONValue] = [:],
        quota: [String: JSONValue] = [:],
        metadata: [String: JSONValue] = [:],
        countryCode: String? = nil,
        country: String? = nil
    ) {
        self.provider = provider
        self.instanceKey = instanceKey
        self.displayName = displayName
        self.observedAt = observedAt
        self.status = status
        self.metrics = metrics
        self.quota = quota
        self.metadata = metadata
        self.countryCode = countryCode
        self.country = country
    }
}

public struct InstanceListResponse: Codable, Hashable, Sendable {
    public let total: Int
    public let offset: Int
    public let limit: Int
    public let items: [InstanceObservation]

    public init(total: Int, offset: Int, limit: Int, items: [InstanceObservation]) {
        self.total = total
        self.offset = offset
        self.limit = limit
        self.items = items
    }
}

public struct AliyunLiveResponse: Codable, Hashable, Sendable {
    public let provider: String
    public let requestedAt: String
    public let completedAt: String
    public let durationMs: Int
    public let total: Int
    public let items: [InstanceObservation]
}

public struct HistoryPoint: Codable, Hashable, Sendable {
    public let observedAt: String
    public let status: String?
    public let metrics: [String: JSONValue]
    public let quota: [String: JSONValue]

    public init(
        observedAt: String,
        status: String? = nil,
        metrics: [String: JSONValue] = [:],
        quota: [String: JSONValue] = [:]
    ) {
        self.observedAt = observedAt
        self.status = status
        self.metrics = metrics
        self.quota = quota
    }
}

public struct InstanceHistoryResponse: Codable, Hashable, Sendable {
    public let provider: String
    public let instanceKey: String
    public let hours: Int
    public let points: [HistoryPoint]

    public init(provider: String, instanceKey: String, hours: Int, points: [HistoryPoint]) {
        self.provider = provider
        self.instanceKey = instanceKey
        self.hours = hours
        self.points = points
    }
}

/// A remote monitoring API endpoint. On iOS, sources connect directly over HTTPS
/// (or private VPN/Tailscale HTTP) with an optional Bearer Token stored in Keychain.
public struct MonitorSource: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var baseURL: String
    public var isEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case baseURL
        case baseUrl
        case isEnabled
    }

    public init(id: UUID = UUID(), name: String, baseURL: String, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.isEnabled = isEnabled
    }

    public static let localTunnelID = UUID(uuidString: "A11CE000-0000-4000-8000-000000000001")!

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL)
            ?? container.decode(String.self, forKey: .baseUrl)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(baseURL, forKey: .baseURL)
        try container.encode(isEnabled, forKey: .isEnabled)
    }

    public var normalizedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
            of: #"/+$"#,
            with: "",
            options: .regularExpression
        )
    }

    public var isLoopback: Bool {
        guard let host = URLComponents(string: normalizedBaseURL)?.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    /// Stable cross-device identity compatible with the macOS app's CloudKit sync.
    public var syncKey: String {
        if id == Self.localTunnelID {
            return "local-tunnel"
        }
        guard var components = URLComponents(string: normalizedBaseURL),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased() else {
            return normalizedBaseURL.lowercased()
        }
        components.scheme = scheme
        components.host = host
        if (scheme == "http" && components.port == 80) ||
            (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        components.query = nil
        components.fragment = nil
        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = path.isEmpty ? "" : "/\(path)"
        return components.string?.lowercased() ?? normalizedBaseURL.lowercased()
    }
}

public struct MonitoredInstance: Codable, Hashable, Sendable, Identifiable {
    public let source: MonitorSource
    public let observation: InstanceObservation

    public init(source: MonitorSource, observation: InstanceObservation) {
        self.source = source
        self.observation = observation
    }

    public var id: String { "\(source.syncKey)|\(observation.provider)|\(observation.instanceKey)" }

    /// Cross-source provider + instance key used to match preferences synced from
    /// macOS's `local-tunnel` source onto an iOS HTTPS source serving the same backend.
    public var providerInstanceKey: String {
        "\(observation.provider)|\(observation.instanceKey)"
    }
}

public struct SourceSnapshot: Sendable {
    public let source: MonitorSource
    public let health: HealthResponse
    public let summary: SummaryResponse
    public let providers: [ProviderStatus]
    public let instances: [MonitoredInstance]

    public init(
        source: MonitorSource,
        health: HealthResponse,
        summary: SummaryResponse,
        providers: [ProviderStatus],
        instances: [MonitoredInstance]
    ) {
        self.source = source
        self.health = health
        self.summary = summary
        self.providers = providers
        self.instances = instances
    }
}

public extension JSONDecoder {
    static var vpsMonitor: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

public extension JSONEncoder {
    static var vpsMonitor: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
