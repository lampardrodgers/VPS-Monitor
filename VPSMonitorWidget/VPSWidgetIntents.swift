import AppIntents
import Foundation
import VPSMonitorCore

enum WidgetSortAppEnum: String, AppEnum {
    case highestTraffic
    case customOrder

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "排序方式")
    }

    static var caseDisplayRepresentations: [WidgetSortAppEnum: DisplayRepresentation] {
        [
            .highestTraffic: DisplayRepresentation(title: "流量占比最高"),
            .customOrder: DisplayRepresentation(title: "App 自定义顺序")
        ]
    }

    var coreMode: WidgetSortMode {
        switch self {
        case .highestTraffic: .highestTraffic
        case .customOrder: .customOrder
        }
    }
}

struct WidgetInstanceEntity: AppEntity {
    let id: String
    let displayName: String
    let providerName: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "VPS 实例")
    }

    static let defaultQuery = WidgetInstanceEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(displayName)", subtitle: "\(providerName)")
    }
}

struct WidgetInstanceEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetInstanceEntity] {
        let all = cachedEntities()
        return all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [WidgetInstanceEntity] {
        cachedEntities()
    }

    func defaultResult() async -> WidgetInstanceEntity? {
        nil
    }

    private func cachedEntities() -> [WidgetInstanceEntity] {
        guard let snapshot = WidgetSnapshotCache.load() else { return [] }
        return snapshot.items.map {
            WidgetInstanceEntity(
                id: $0.id,
                displayName: $0.displayName,
                providerName: $0.providerDisplayName
            )
        }
    }
}

struct VPSWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "VPS Monitor 小组件设置" }
    static var description: IntentDescription {
        IntentDescription("自定义排序方式或指定优先展示的 VPS 节点。")
    }

    @Parameter(title: "排序方式", default: .highestTraffic)
    var sortMode: WidgetSortAppEnum

    @Parameter(title: "优先展示节点")
    var pinnedInstance: WidgetInstanceEntity?

    init() {
        self.sortMode = .highestTraffic
        self.pinnedInstance = nil
    }

    init(sortMode: WidgetSortAppEnum, pinnedInstance: WidgetInstanceEntity? = nil) {
        self.sortMode = sortMode
        self.pinnedInstance = pinnedInstance
    }
}
