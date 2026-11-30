import SwiftUI

enum AppMode: String {
    case study, sport
}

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

enum SportSection: String, CaseIterable, Identifiable {
    case overview = "Overview", pushups = "Push-ups", pullups = "Pull-ups", plank = "Plank", running = "Running", sports = "Sports"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .pushups: return ActivityKind.pushups.icon
        case .pullups: return ActivityKind.pullups.icon
        case .plank: return ActivityKind.plank.icon
        case .running: return ActivityKind.run.icon
        case .sports: return ActivityKind.sport.icon
        }
    }
}

struct ContentView: View {
    @AppStorage("app.mode") private var mode: AppMode = .study
    @State private var selection: AppSection? = .study
    @State private var sportSelection: SportSection? = .overview
    @EnvironmentObject var store: Store
    @EnvironmentObject var pomo: PomodoroModel

    var body: some View {
        NavigationSplitView {
            Group {
                if mode == .study {
                    List(AppSection.allCases, selection: $selection) { s in
                        Label(s.rawValue, systemImage: s.icon).tag(s)
                    }
                } else {
                    List(SportSection.allCases, selection: $sportSelection) { s in
                        Label(s.rawValue, systemImage: s.icon).tag(s)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .top) {
                // Switch between the study and sport halves of the app.
                Picker("Section", selection: $mode) {
                    Label("Study", systemImage: "book").tag(AppMode.study)
                    Label("Sport", systemImage: "figure.run").tag(AppMode.sport)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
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
            if mode == .study {
                switch selection ?? .study {
                case .study: StudyView()
                case .pomodoro: PomodoroView()
                case .tasks: TasksView()
                case .stats: StatsView()
                case .overview: OverviewView()
                case .audit: TimeAuditView()
                case .attendance: AttendanceView()
                }
            } else {
                switch sportSelection ?? .overview {
                case .overview: SportOverviewView()
                case .pushups: ActivityLogView(kind: .pushups).id(SportSection.pushups)
                case .pullups: ActivityLogView(kind: .pullups).id(SportSection.pullups)
                case .plank: ActivityLogView(kind: .plank).id(SportSection.plank)
                case .running: ActivityLogView(kind: .run).id(SportSection.running)
                case .sports: ActivityLogView(kind: .sport).id(SportSection.sports)
                }
            }
        }
        .onAppear { pomo.store = store }
    }
}
