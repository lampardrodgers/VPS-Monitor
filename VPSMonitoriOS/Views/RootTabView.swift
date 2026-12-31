import SwiftUI
import VPSMonitorCore

struct RootTabView: View {
    @ObservedObject var store: IOSMonitorStore
    @State private var selectedTab = 0
    @State private var selectedProviderFilter: String?
    @State private var showingWidgetPreviewSheet = ProcessInfo.processInfo.arguments.contains("-showWidgetPreview")

    var body: some View {
        TabView(selection: $selectedTab) {
            ServerListView(
                store: store,
                selectedProviderFilter: $selectedProviderFilter
            )
            .tabItem {
                Label("总览", systemImage: "server.rack")
            }
            .tag(0)

            ProvidersView(store: store) { provider in
                selectedProviderFilter = provider
                selectedTab = 0
            }
            .tabItem {
                Label("供应商", systemImage: "building.2")
            }
            .tag(1)

            SettingsView(store: store)
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
            .tag(2)
        }
        .sheet(isPresented: $showingWidgetPreviewSheet) {
            NavigationStack {
                WidgetPreviewView(store: store)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                showingWidgetPreviewSheet = false
                            }
                        }
                    }
            }
        }
    }
}
