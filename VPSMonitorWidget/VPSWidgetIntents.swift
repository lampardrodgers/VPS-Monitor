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

enum WidgetHeaderTrafficAppEnum: String, AppEnum {
    case allVPS
    case displayedVPS

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "右上角流量统计")
    }

    static var caseDisplayRepresentations: [WidgetHeaderTrafficAppEnum: DisplayRepresentation] {
        [
            .allVPS: DisplayRepresentation(title: "全部 VPS 总流量"),
            .displayedVPS: DisplayRepresentation(title: "当前展示 VPS 流量")
        ]
    }

    var coreScope: WidgetHeaderTrafficScope {
        switch self {
        case .allVPS: .allVPS
        case .displayedVPS: .displayedVPS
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
        IntentDescription("默认跟随 App 里的小组件设置，也可以为这一个小组件单独指定 VPS、排序和流量统计方式。")
    }

    @Parameter(title: "单独指定 VPS（留空跟随 App）")
    var selectedInstances: [WidgetInstanceEntity]?

    @Parameter(title: "仅显示指定节点", default: true)
    var onlyShowSelected: Bool

    @Parameter(title: "排序与统计跟随 App", default: true)
    var followsAppSettings: Bool

    @Parameter(title: "右上角流量统计", default: .allVPS)
    var headerTrafficScope: WidgetHeaderTrafficAppEnum

    @Parameter(title: "排序方式", default: .highestTraffic)
    var sortMode: WidgetSortAppEnum

    static var parameterSummary: some ParameterSummary {
        When(\.$followsAppSettings, .equalTo, true) {
            Summary {
                \.$selectedInstances
                \.$onlyShowSelected
                \.$followsAppSettings
            }
        } otherwise: {
            Summary {
                \.$selectedInstances
                \.$onlyShowSelected
                \.$followsAppSettings
                \.$headerTrafficScope
                \.$sortMode
            }
        }
    }

    /// Combines this widget's own choices with the settings saved in the app.
    func resolvedPreferences(app: WidgetPreferences = .load()) -> WidgetPreferences {
        var result = app
        if !followsAppSettings {
            result.sortMode = sortMode.coreMode
            result.headerTrafficScope = headerTrafficScope.coreScope
        }
        let ownSelection = selectedInstances?.map(\.id) ?? []
        if !ownSelection.isEmpty {
            result.selectedIDs = ownSelection
            result.onlyShowSelected = onlyShowSelected
        }
        return result
    }
}
