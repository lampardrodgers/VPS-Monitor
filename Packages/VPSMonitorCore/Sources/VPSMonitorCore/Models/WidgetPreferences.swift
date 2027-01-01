import Foundation

/// App-wide widget display settings. Edited in the app, stored in the shared App Group and read by
/// every placed widget that follows the app's settings.
public struct WidgetPreferences: Codable, Hashable, Sendable {
    public var sortMode: WidgetSortMode
    public var headerTrafficScope: WidgetHeaderTrafficScope
    public var selectedIDs: [String]
    public var onlyShowSelected: Bool

    public init(
        sortMode: WidgetSortMode = .highestTraffic,
        headerTrafficScope: WidgetHeaderTrafficScope = .allVPS,
        selectedIDs: [String] = [],
        onlyShowSelected: Bool = true
    ) {
        self.sortMode = sortMode
        self.headerTrafficScope = headerTrafficScope
        self.selectedIDs = selectedIDs
        self.onlyShowSelected = onlyShowSelected
    }

    public static func load(defaults: UserDefaults = SharedAppIdentifiers.sharedDefaults) -> WidgetPreferences {
        if let data = defaults.data(forKey: SharedDefaultsKeys.widgetPreferences),
           let value = try? JSONDecoder().decode(WidgetPreferences.self, from: data) {
            return value
        }
        // Carry over the sort order saved by versions that only stored that one setting.
        let legacySort = defaults.string(forKey: SharedDefaultsKeys.widgetDefaultSort)
            .flatMap(WidgetSortMode.init(rawValue:))
        return WidgetPreferences(sortMode: legacySort ?? .highestTraffic)
    }

    public func save(defaults: UserDefaults = SharedAppIdentifiers.sharedDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: SharedDefaultsKeys.widgetPreferences)
    }
}
