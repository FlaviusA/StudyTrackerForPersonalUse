import SwiftUI

enum AppMode: String {
    case study, sport, life
}

enum AppSection: String, CaseIterable, Identifiable {
    case study = "Study Log", pomodoro = "Pomodoro", tasks = "Tasks", calendar = "Calendar", exams = "Exams", stats = "Time Stats",
         overview = "Overview", audit = "Time Audit", attendance = "Attendance", grades = "Grades"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .study: return "book.fill"
        case .pomodoro: return "timer"
        case .tasks: return "list.bullet.clipboard"
        case .calendar: return "calendar"
        case .exams: return "calendar.badge.clock"
        case .stats: return "chart.bar.fill"
        case .overview: return "chart.line.uptrend.xyaxis"
        case .audit: return "hourglass"
        case .attendance: return "checklist"
        case .grades: return "graduationcap.fill"
        }
    }
}

enum SportSection: String, CaseIterable, Identifiable {
    case overview = "Overview", workouts = "Workouts", pushups = "Push-ups", pullups = "Pull-ups", plank = "Plank",
         running = "Running", sports = "Sports"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .workouts: return "list.star"
        case .pushups: return ActivityKind.pushups.icon
        case .pullups: return ActivityKind.pullups.icon
        case .plank: return ActivityKind.plank.icon
        case .running: return ActivityKind.run.icon
        case .sports: return ActivityKind.sport.icon
        }
    }
}

enum LifeSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", review = "Weekly Review", goals = "Goals", habits = "Habits", spending = "Spending"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .dashboard: return "star.circle.fill"
        case .review: return "doc.text.magnifyingglass"
        case .goals: return "target"
        case .habits: return "checkmark.circle"
        case .spending: return "banknote"
        }
    }
}

struct ContentView: View {
    @AppStorage("app.mode") private var mode: AppMode = .study
    // One selection for the single sidebar list, plus the last page used in each part of the app.
    @State private var selection: SidebarItem?
    @State private var lastStudy: AppSection = .study
    @State private var lastSport: SportSection = .overview
    @State private var lastLife: LifeSection = .dashboard
    @EnvironmentObject var store: Store

    enum SidebarItem: Hashable {
        case study(AppSection), sport(SportSection), life(LifeSection)
    }

    private func remembered(_ m: AppMode) -> SidebarItem {
        switch m {
        case .study: return .study(lastStudy)
        case .sport: return .sport(lastSport)
        case .life: return .life(lastLife)
        }
    }

    /// Switching parts swaps the rows of the same list (no new list, no animation), so nothing flickers.
    private var modeBinding: Binding<AppMode> {
        Binding(get: { mode }, set: { newMode in
            guard newMode != mode else { return }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                mode = newMode
                selection = remembered(newMode)
            }
        })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                switch mode {
                case .study:
                    ForEach(AppSection.allCases) { s in Label(s.rawValue, systemImage: s.icon).tag(SidebarItem.study(s)) }
                case .sport:
                    ForEach(SportSection.allCases) { s in Label(s.rawValue, systemImage: s.icon).tag(SidebarItem.sport(s)) }
                case .life:
                    ForEach(LifeSection.allCases) { s in Label(s.rawValue, systemImage: s.icon).tag(SidebarItem.life(s)) }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .top) {
                VStack(spacing: 8) {
                    // Switch between the study, sport and life parts of the app.
                    Picker("Section", selection: modeBinding) {
                        Text("Study").tag(AppMode.study)
                        Text("Sport").tag(AppMode.sport)
                        Text("Life").tag(AppMode.life)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, 10)
                    LevelBadge()
                }
                .padding(.vertical, 6)
            }
            .safeAreaInset(edge: .bottom) {
                // App name and signature at the foot of the sidebar; never block clicks.
                VStack(spacing: 6) {
                    AppVersionLabel()
                    AppWordmark()
                    Image("Signature")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64)
                        .foregroundStyle(Color.primary.opacity(0.22))
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            }
        } detail: {
            detail(for: selection ?? remembered(mode))
        }
        .onAppear { if selection == nil { selection = remembered(mode) } }
        .onChange(of: selection) { _, item in
            switch item {
            case .study(let s): lastStudy = s
            case .sport(let s): lastSport = s
            case .life(let s): lastLife = s
            case nil: break
            }
        }
        .overlay(alignment: .top) {
            if let banner = store.banner {
                Text(banner)
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.yellow.opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
                    .shadow(radius: 6)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.banner = nil }
            }
        }
        .overlay(alignment: .topTrailing) {
            if let gain = store.xpGain {
                Label("+\(max(Int(gain.amount.rounded()), 1)) XP", systemImage: "star.fill")
                    .font(.headline)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.yellow.opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
                    .shadow(radius: 4)
                    .padding(.top, 12).padding(.trailing, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.35), value: store.xpGain)
        .task(id: store.xpGain) {
            guard store.xpGain != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            store.xpGain = nil
        }
        .animation(.spring(duration: 0.35), value: store.banner)
        .task(id: store.banner) {
            guard store.banner != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            store.banner = nil
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .study(let s):
            switch s {
            case .study: StudyView()
            case .pomodoro: PomodoroView()
            case .tasks: TasksView()
            case .calendar: CalendarView()
            case .exams: ExamsView()
            case .stats: StatsView()
            case .overview: OverviewView()
            case .audit: TimeAuditView()
            case .attendance: AttendanceView()
            case .grades: GradesView()
            }
        case .sport(let s):
            switch s {
            case .overview: SportOverviewView()
            case .workouts: WorkoutsView()
            case .pushups: ActivityLogView(kind: .pushups).id(SportSection.pushups)
            case .pullups: ActivityLogView(kind: .pullups).id(SportSection.pullups)
            case .plank: ActivityLogView(kind: .plank).id(SportSection.plank)
            case .running: ActivityLogView(kind: .run).id(SportSection.running)
            case .sports: ActivityLogView(kind: .sport).id(SportSection.sports)
            }
        case .life(let s):
            switch s {
            case .dashboard: LifeDashboardView()
            case .review: WeeklyReviewView()
            case .goals: GoalsView()
            case .habits: HabitsView()
            case .spending: SpendingView()
            }
        }
    }
}
