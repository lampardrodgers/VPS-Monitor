import CloudKit
import Foundation

public enum CloudSyncStatus: Equatable, Sendable {
    case disabled
    case syncing
    case waitingForNetwork
    case synced(Date)
    case unavailable(String)
    case failed(String)

    public var title: String {
        switch self {
        case .disabled: "未启用"
        case .syncing: "同步中"
        case .waitingForNetwork: "等待网络"
        case .synced: "已同步"
        case .unavailable: "iCloud 不可用"
        case .failed: "同步失败"
        }
    }

    public var systemImage: String {
        switch self {
        case .disabled: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .waitingForNetwork: "wifi.slash"
        case .synced: "checkmark.icloud"
        case .unavailable, .failed: "exclamationmark.icloud"
        }
    }

    public var detail: String? {
        switch self {
        case .disabled, .syncing, .waitingForNetwork, .synced: nil
        case let .unavailable(message), let .failed(message): message
        }
    }
}

public struct CloudSyncSummary: Equatable, Sendable {
    public let localSourceCount: Int
    public let cloudSourceCount: Int
    public let mergedSourceCount: Int
    public let duplicateSourceCount: Int
    public let localPreferenceCount: Int
    public let cloudPreferenceCount: Int
    public let mergedPreferenceCount: Int
    public let completedAt: Date

    public var text: String {
        "本机 \(localSourceCount) 个、云端 \(cloudSourceCount) 个，合并后 \(mergedSourceCount) 个监控源" +
            (duplicateSourceCount > 0 ? "，去重 \(duplicateSourceCount) 个" : "")
    }
}

public struct CloudSyncSourceEntry: Codable, Equatable, Sendable {
    public var key: String
    public var id: UUID
    public var name: String
    public var baseURL: String
    public var isEnabled: Bool
    public var updatedAt: Date
    public var deletedAt: Date?

    public var isDeleted: Bool { deletedAt != nil }

    public init(
        key: String,
        id: UUID,
        name: String,
        baseURL: String,
        isEnabled: Bool,
        updatedAt: Date,
        deletedAt: Date? = nil
    ) {
        self.key = key
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.isEnabled = isEnabled
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public func source() -> MonitorSource {
        MonitorSource(id: id, name: name, baseURL: baseURL, isEnabled: isEnabled)
    }
}

public struct CloudSyncPreferenceEntry: Codable, Equatable, Sendable {
    public var id: String
    public var alias: String?
    public var countryOverride: String?
    public var countryOverrideCleared: Bool
    public var manualResetTime: Date?
    public var resetDayAnchor: Int?
    public var autoAdvance: Bool
    public var updatedAt: Date

    public init(
        id: String,
        alias: String?,
        countryOverride: String?,
        manualResetTime: Date?,
        resetDayAnchor: Int?,
        autoAdvance: Bool,
        updatedAt: Date,
        countryOverrideCleared: Bool = false
    ) {
        self.id = id
        self.alias = alias
        self.countryOverride = countryOverride
        self.countryOverrideCleared = countryOverrideCleared
        self.manualResetTime = manualResetTime
        self.resetDayAnchor = resetDayAnchor
        self.autoAdvance = autoAdvance
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case alias
        case countryOverride
        case countryOverrideCleared
        case manualResetTime
        case resetDayAnchor
        case autoAdvance
        case updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        alias = try container.decodeIfPresent(String.self, forKey: .alias)
        countryOverride = try container.decodeIfPresent(String.self, forKey: .countryOverride)
        countryOverrideCleared = try container.decodeIfPresent(Bool.self, forKey: .countryOverrideCleared) ?? false
        manualResetTime = try container.decodeIfPresent(Date.self, forKey: .manualResetTime)
        resetDayAnchor = try container.decodeIfPresent(Int.self, forKey: .resetDayAnchor)
        autoAdvance = try container.decode(Bool.self, forKey: .autoAdvance)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }
}

public struct CloudSyncSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var sources: [CloudSyncSourceEntry]
    public var preferences: [CloudSyncPreferenceEntry]
    public var order: [String]
    public var orderUpdatedAt: Date

    public init(
        version: Int = CloudSyncSnapshot.currentVersion,
        sources: [CloudSyncSourceEntry],
        preferences: [CloudSyncPreferenceEntry],
        order: [String],
        orderUpdatedAt: Date
    ) {
        self.version = version
        self.sources = sources
        self.preferences = preferences
        self.order = order
        self.orderUpdatedAt = orderUpdatedAt
    }

    public static func bootstrap(
        sources: [MonitorSource],
        order: [String],
        aliases: [String: String],
        countryOverrides: [String: String],
        clearedCountryOverrideIDs: Set<String> = [],
        manualResetTimes: [String: Date],
        autoAdvanceResetTimeIDs: Set<String>,
        resetDayAnchors: [String: Int]
    ) -> CloudSyncSnapshot {
        let now = Date()
        let sourceEntries = sources.map {
            CloudSyncSourceEntry(
                key: $0.syncKey,
                id: $0.id,
                name: $0.name,
                baseURL: $0.normalizedBaseURL,
                isEnabled: $0.isEnabled,
                updatedAt: now,
                deletedAt: nil
            )
        }
        var preferenceIDs = Set(aliases.keys)
        preferenceIDs.formUnion(countryOverrides.keys)
        preferenceIDs.formUnion(manualResetTimes.keys)
        preferenceIDs.formUnion(autoAdvanceResetTimeIDs)
        preferenceIDs.formUnion(resetDayAnchors.keys)
        let preferences = preferenceIDs.sorted().map { id in
            CloudSyncPreferenceEntry(
                id: id,
                alias: aliases[id],
                countryOverride: countryOverrides[id],
                manualResetTime: manualResetTimes[id],
                resetDayAnchor: resetDayAnchors[id],
                autoAdvance: autoAdvanceResetTimeIDs.contains(id),
                updatedAt: now,
                countryOverrideCleared: clearedCountryOverrideIDs.contains(id) && countryOverrides[id] == nil
            )
        }
        return CloudSyncSnapshot(
            version: currentVersion,
            sources: sourceEntries,
            preferences: preferences,
            order: order,
            orderUpdatedAt: now
        )
    }
}

public struct CloudSyncMergeResult: Sendable {
    public let snapshot: CloudSyncSnapshot
    public let summary: CloudSyncSummary
}

public enum CloudSyncMerger {
    public static func merge(
        local: CloudSyncSnapshot,
        cloud: CloudSyncSnapshot?,
        completedAt: Date = Date()
    ) -> CloudSyncMergeResult {
        guard let cloud else {
            return CloudSyncMergeResult(
                snapshot: local,
                summary: CloudSyncSummary(
                    localSourceCount: activeSourceCount(local),
                    cloudSourceCount: 0,
                    mergedSourceCount: activeSourceCount(local),
                    duplicateSourceCount: 0,
                    localPreferenceCount: local.preferences.count,
                    cloudPreferenceCount: 0,
                    mergedPreferenceCount: local.preferences.count,
                    completedAt: completedAt
                )
            )
        }

        var sourcesByKey: [String: CloudSyncSourceEntry] = [:]
        for entry in local.sources { sourcesByKey[entry.key] = entry }
        for entry in cloud.sources {
            if let existing = sourcesByKey[entry.key] {
                sourcesByKey[entry.key] = preferredSource(existing, entry)
            } else {
                sourcesByKey[entry.key] = entry
            }
        }

        var preferencesByID: [String: CloudSyncPreferenceEntry] = [:]
        for entry in local.preferences { preferencesByID[entry.id] = entry }
        for entry in cloud.preferences {
            if let existing = preferencesByID[entry.id] {
                preferencesByID[entry.id] = mergePreferenceEntries(existing, entry)
            } else {
                preferencesByID[entry.id] = entry
            }
        }

        let primaryOrder = local.orderUpdatedAt >= cloud.orderUpdatedAt ? local.order : cloud.order
        let secondaryOrder = local.orderUpdatedAt >= cloud.orderUpdatedAt ? cloud.order : local.order
        var mergedOrder: [String] = []
        var seen: Set<String> = []
        for id in primaryOrder + secondaryOrder where seen.insert(id).inserted {
            mergedOrder.append(id)
        }

        let merged = CloudSyncSnapshot(
            version: max(local.version, cloud.version),
            sources: sourcesByKey.values.sorted { $0.key < $1.key },
            preferences: preferencesByID.values.sorted { $0.id < $1.id },
            order: mergedOrder,
            orderUpdatedAt: max(local.orderUpdatedAt, cloud.orderUpdatedAt)
        )
        let localCount = activeSourceCount(local)
        let cloudCount = activeSourceCount(cloud)
        let mergedCount = activeSourceCount(merged)
        return CloudSyncMergeResult(
            snapshot: merged,
            summary: CloudSyncSummary(
                localSourceCount: localCount,
                cloudSourceCount: cloudCount,
                mergedSourceCount: mergedCount,
                duplicateSourceCount: max(0, localCount + cloudCount - mergedCount),
                localPreferenceCount: local.preferences.count,
                cloudPreferenceCount: cloud.preferences.count,
                mergedPreferenceCount: merged.preferences.count,
                completedAt: completedAt
            )
        )
    }

    private static func activeSourceCount(_ snapshot: CloudSyncSnapshot) -> Int {
        snapshot.sources.count(where: { !$0.isDeleted })
    }

    private static func preferredSource(
        _ first: CloudSyncSourceEntry,
        _ second: CloudSyncSourceEntry
    ) -> CloudSyncSourceEntry {
        if let firstDeletedAt = first.deletedAt, firstDeletedAt >= second.updatedAt { return first }
        if let secondDeletedAt = second.deletedAt, secondDeletedAt >= first.updatedAt { return second }
        return first.updatedAt > second.updatedAt ? first : second
    }

    public static func mergePreferenceEntries(
        _ first: CloudSyncPreferenceEntry,
        _ second: CloudSyncPreferenceEntry
    ) -> CloudSyncPreferenceEntry {
        let newer = first.updatedAt > second.updatedAt ? first : second
        let older = first.updatedAt > second.updatedAt ? second : first

        let countryOverride: String?
        let countryOverrideCleared: Bool
        if let value = newer.countryOverride {
            countryOverride = value
            countryOverrideCleared = false
        } else if newer.countryOverrideCleared {
            countryOverride = nil
            countryOverrideCleared = true
        } else if let value = older.countryOverride {
            countryOverride = value
            countryOverrideCleared = false
        } else {
            countryOverride = nil
            countryOverrideCleared = older.countryOverrideCleared
        }

        return CloudSyncPreferenceEntry(
            id: newer.id,
            alias: newer.alias ?? older.alias,
            countryOverride: countryOverride,
            manualResetTime: newer.manualResetTime,
            resetDayAnchor: newer.resetDayAnchor,
            autoAdvance: newer.autoAdvance,
            updatedAt: newer.updatedAt,
            countryOverrideCleared: countryOverrideCleared
        )
    }
}

public enum CloudSyncError: LocalizedError {
    case accountUnavailable(String)
    case networkUnavailable(String)
    case invalidRecord
    case conflictRetryExhausted

    public var errorDescription: String? {
        switch self {
        case let .accountUnavailable(message), let .networkUnavailable(message): message
        case .invalidRecord: "iCloud 同步记录格式无法读取"
        case .conflictRetryExhausted: "iCloud 同步发生连续冲突，请稍后重试"
        }
    }
}

@MainActor
public final class CloudSyncService {
    public static let containerIdentifier = SharedAppIdentifiers.cloudKitContainer
    private static let recordType = "VPSMonitorPreferences"
    private static let recordName = "preferences"

    private var container: CKContainer?
    private var database: CKDatabase?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(container: CKContainer? = nil) {
        self.container = container
        self.database = container?.privateCloudDatabase
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func sync(local: CloudSyncSnapshot) async throws -> CloudSyncMergeResult {
        let (container, database) = configuredCloudKit()
        try await ensureAccount(container)

        var record = try await fetchRecord(database)
        var cloudSnapshot = try decode(record)
        var merged = CloudSyncMerger.merge(local: local, cloud: cloudSnapshot)

        for _ in 0..<3 {
            let recordToSave = record ?? CKRecord(
                recordType: Self.recordType,
                recordID: CKRecord.ID(recordName: Self.recordName)
            )
            recordToSave["version"] = NSNumber(value: merged.snapshot.version)
            recordToSave["payload"] = try encoder.encode(merged.snapshot) as NSData

            do {
                _ = try await database.save(recordToSave)
                return merged
            } catch let error as CKError where error.code == .serverRecordChanged {
                if let serverRecord = error.serverRecord {
                    record = serverRecord
                } else {
                    record = try await fetchRecord(database)
                }
                cloudSnapshot = try decode(record)
                merged = CloudSyncMerger.merge(local: local, cloud: cloudSnapshot)
            } catch let error as CKError where error.code == .unknownItem {
                record = nil
            }
        }

        throw CloudSyncError.conflictRetryExhausted
    }

    private func configuredCloudKit() -> (CKContainer, CKDatabase) {
        if let container, let database {
            return (container, database)
        }
        let container = CKContainer(identifier: Self.containerIdentifier)
        let database = container.privateCloudDatabase
        self.container = container
        self.database = database
        return (container, database)
    }

    private func ensureAccount(_ container: CKContainer) async throws {
        do {
            switch try await container.accountStatus() {
            case .available: return
            case .noAccount: throw CloudSyncError.accountUnavailable("当前设备没有登录 iCloud")
            case .restricted: throw CloudSyncError.accountUnavailable("当前 iCloud 账户受到限制")
            case .couldNotDetermine: throw CloudSyncError.accountUnavailable("暂时无法确认 iCloud 账户状态")
            case .temporarilyUnavailable: throw CloudSyncError.accountUnavailable("iCloud 暂时不可用")
            @unknown default: throw CloudSyncError.accountUnavailable("无法确认 iCloud 账户状态")
            }
        } catch let error as CloudSyncError {
            throw error
        } catch let error as CKError {
            throw CloudSyncError.accountUnavailable(message(for: error))
        }
    }

    private func fetchRecord(_ database: CKDatabase) async throws -> CKRecord? {
        do {
            return try await database.record(for: CKRecord.ID(recordName: Self.recordName))
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        } catch let error as CKError {
            if error.code == .networkFailure || error.code == .networkUnavailable {
                throw CloudSyncError.networkUnavailable(message(for: error))
            }
            throw CloudSyncError.accountUnavailable(message(for: error))
        }
    }

    private func decode(_ record: CKRecord?) throws -> CloudSyncSnapshot? {
        guard let record else { return nil }
        let value = record["payload"]
        let data: Data?
        if let value = value as? Data {
            data = value
        } else if let value = value as? NSData {
            data = Data(referencing: value)
        } else {
            data = nil
        }
        guard let data else { throw CloudSyncError.invalidRecord }
        return try decoder.decode(CloudSyncSnapshot.self, from: data)
    }

    private func message(for error: CKError) -> String {
        switch error.code {
        case .notAuthenticated: "请先在系统设置中登录 iCloud"
        case .networkFailure, .networkUnavailable: "当前没有可用网络，恢复网络后会自动重试"
        case .serviceUnavailable, .requestRateLimited, .accountTemporarilyUnavailable: "iCloud 暂时繁忙，稍后会自动重试"
        default: error.localizedDescription
        }
    }
}
