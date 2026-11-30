import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case study = "Study Log", pomodoro = "Pomodoro", tasks = "Tasks", stats = "Time Stats", overview = "Overview", audit = "Time Audit", attendance = "Attendance"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .study: return "book.fill"
        case .pomodoro: return "timer"
        case .tasks: return "list.bullet.clipboard"
        case .stats: return "chart.bar.fill"
        case .overview: return "chart.line.uptrend.xyaxis"
        case .audit: return "hourglass"
        case .attendance: return "checklist"
        }
    }
}

struct ContentView: View {
    @State private var selection: AppSection? = .study
    @EnvironmentObject var store: Store
    @EnvironmentObject var pomo: PomodoroModel
    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { s in
                Label(s.rawValue, systemImage: s.icon).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
            .safeAreaInset(edge: .bottom) {
                // Signature at the foot of the sidebar: small and faint, never blocks clicks.
                Image("Signature")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64)
                    .foregroundStyle(Color.primary.opacity(0.22))
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } detail: {
            switch selection ?? .study {
            case .study: StudyView()
            case .pomodoro: PomodoroView()
            case .tasks: TasksView()
            case .stats: StatsView()
            case .overview: OverviewView()
            case .audit: TimeAuditView()
            case .attendance: AttendanceView()
            }
        }
        .onAppear { pomo.store = store }
    }
}
