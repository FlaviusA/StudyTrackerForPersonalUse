import SwiftUI

@main
struct LevelUpYourLifeApp: App {
    @StateObject private var store = Store()
    @StateObject private var pomo = PomodoroModel()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(pomo)
                .frame(minWidth: 820, minHeight: 560)
        }
    }
}
