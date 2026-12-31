import SwiftUI
import VPSMonitorCore

@main
struct VPSMonitoriOSApp: App {
    @StateObject private var store = IOSMonitorStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView(store: store)
                .task {
                    store.startCloudSyncLoopIfEnabled()
                    if !store.sources.isEmpty {
                        await store.refreshAll()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active, !store.sources.isEmpty {
                        Task {
                            await store.refreshIfStale()
                        }
                    }
                }
        }
    }
}
