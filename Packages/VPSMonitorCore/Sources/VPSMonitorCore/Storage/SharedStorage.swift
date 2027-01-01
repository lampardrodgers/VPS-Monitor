import Foundation
import Security

public enum SharedAppIdentifiers {
    public static let appGroup = "group.com.lampardrodgers.vpsmonitor"
    public static let keychainService = "com.lampardrodgers.vpsmonitor.ios.tokens"
    public static let cloudKitContainer = "iCloud.com.lampardrodgers.vpsmonitor.menubar"

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }
}

public enum SharedDefaultsKeys {
    public static let sources = "monitor.sources.v1"
    public static let cachedInstances = "monitor.cachedInstances.v1"
    public static let instanceOrder = "monitor.instanceOrder.v1"
    public static let manualResetTimes = "monitor.manualResetTimes.v1"
    public static let aliases = "monitor.instanceAliases.v1"
    public static let autoAdvanceResetTimes = "monitor.autoAdvanceResetTimes.v1"
    public static let resetDayAnchors = "monitor.resetDayAnchors.v1"
    public static let countryOverrides = "monitor.countryOverrides.v1"
    public static let clearedCountryOverrides = "monitor.clearedCountryOverrides.v1"
    public static let trafficSelection = "monitor.trafficSelection.v1"
    public static let syncSnapshot = "monitor.cloudSyncSnapshot.v1"
    public static let cloudSyncEnabled = "monitor.cloudSyncEnabled.v1"
    public static let lastCloudSyncAt = "monitor.lastCloudSyncAt.v1"
    public static let widgetSnapshot = "monitor.widgetSnapshot.v1"
    public static let widgetPreferences = "monitor.widgetPreferences.v1"
    public static let lastRefreshAt = "monitor.lastRefreshAt.v1"
    /// Legacy: only read to migrate into `widgetPreferences`.
    public static let widgetDefaultSort = "monitor.widgetDefaultSort.v1"
    public static let aliyunAutoRefresh = "monitor.aliyunAutoRefresh.v1"
}

/// Persists the compact widget snapshot inside the shared App Group defaults
/// so WidgetKit extensions can render immediately without waiting on network I/O.
public enum WidgetSnapshotCache {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public static func save(_ snapshot: WidgetSnapshot, defaults: UserDefaults = SharedAppIdentifiers.sharedDefaults) {
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: SharedDefaultsKeys.widgetSnapshot)
    }

    public static func load(defaults: UserDefaults = SharedAppIdentifiers.sharedDefaults) -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: SharedDefaultsKeys.widgetSnapshot) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}

/// Stores per-source Bearer Tokens securely in the system Keychain, optionally shared
/// across the iOS app and WidgetKit extension via a Keychain Access Group.
public final class KeychainTokenStore: Sendable {
    private let service: String
    private let accessGroup: String?

    public static let shared = KeychainTokenStore(
        service: SharedAppIdentifiers.keychainService,
        accessGroup: resolvedAccessGroup()
    )

    private static func resolvedAccessGroup() -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "KeychainAccessGroup") as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return nil }
        return trimmed
    }

    public init(
        service: String = SharedAppIdentifiers.keychainService,
        accessGroup: String? = nil
    ) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public func token(for sourceID: UUID) -> String? {
        let account = sourceID.uuidString
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecMissingEntitlement, accessGroup != nil {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemCopyMatching(query as CFDictionary, &result)
        }
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    @discardableResult
    public func saveToken(_ token: String?, for sourceID: UUID) -> Bool {
        let trimmed = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return deleteToken(for: sourceID)
        }

        let account = sourceID.uuidString
        let data = Data(trimmed.utf8)
        let query = baseQuery(account: account)

        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        var status = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        if status == errSecMissingEntitlement, accessGroup != nil {
            var fallback = baseQuery(account: account, includeAccessGroup: false)
            var fallbackStatus = SecItemUpdate(fallback as CFDictionary, updateAttributes as CFDictionary)
            if fallbackStatus == errSecItemNotFound {
                fallback[kSecValueData as String] = data
                fallback[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
                fallbackStatus = SecItemAdd(fallback as CFDictionary, nil)
            }
            return fallbackStatus == errSecSuccess
        }
        return status == errSecSuccess
    }

    @discardableResult
    public func deleteToken(for sourceID: UUID) -> Bool {
        let account = sourceID.uuidString
        var query = baseQuery(account: account)
        var status = SecItemDelete(query as CFDictionary)
        if status == errSecMissingEntitlement, accessGroup != nil {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemDelete(query as CFDictionary)
        }
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private func baseQuery(account: String, includeAccessGroup: Bool = true) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if includeAccessGroup, let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}
