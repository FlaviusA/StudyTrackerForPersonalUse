import SwiftUI

@main
struct LevelUpMobileApp: App {
    @StateObject private var sync = MobileSync()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayTab().tabItem { Label("Today", systemImage: "star.circle.fill") }
                MobileStatsTab().tabItem { Label("Stats", systemImage: "chart.bar.fill") }
                LogTab().tabItem { Label("Log", systemImage: "plus.circle.fill") }
                SyncTab().tabItem { Label("Sync", systemImage: "icloud") }
            }
            .environmentObject(sync)
            .environmentObject(sync.store)
            .onChange(of: phase) { _, p in if p == .active { sync.refresh() } }
        }
    }
}
