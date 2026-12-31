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
        return identifiers.compactMap { id in all.first(where: { $0.id == id }) }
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
        IntentDescription("可自由选定具体要展示的 VPS 节点（支持多选），或按流量占比 / 自定义顺序自动排序。")
    }

    @Parameter(title: "指定展示的 VPS")
    var selectedInstances: [WidgetInstanceEntity]?

    @Parameter(title: "仅显示指定节点", default: true)
    var onlyShowSelected: Bool

    @Parameter(title: "未指定时的排序", default: .highestTraffic)
    var sortMode: WidgetSortAppEnum

    init() {
        self.selectedInstances = nil
        self.onlyShowSelected = true
        self.sortMode = .highestTraffic
    }

    init(
        selectedInstances: [WidgetInstanceEntity]? = nil,
        onlyShowSelected: Bool = true,
        sortMode: WidgetSortAppEnum = .highestTraffic
    ) {
        self.selectedInstances = selectedInstances
        self.onlyShowSelected = onlyShowSelected
        self.sortMode = sortMode
    }
}
