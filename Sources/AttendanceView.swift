import SwiftUI

struct AttendanceView: View {
    @EnvironmentObject var store: Store
    @State private var selection: UUID?
    @State private var showingAdd = false
    @AppStorage("sort.courses") private var sort: ListSort = .none

    private var sortedCourses: [Course] {
        sort == .name
            ? store.courses.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            : store.courses
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(sortedCourses, selection: $selection) { c in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.name).font(.headline)
                            Text("\(c.attended) / \(c.required) required").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if c.reached {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                        } else if c.outlook.severity > 0 {
                            Image(systemName: c.outlook.icon).foregroundStyle(c.outlook.severity == 2 ? .red : .orange)
                                .help(c.outlook.text)
                        }
                    }
                    .tag(c.id)
                }
                Divider()
                Button { showingAdd = true } label: { Label("Add subject", systemImage: "plus") }
                    .padding(8)
            }
            .frame(width: 240)

            Divider()

            Group {
                if let i = store.courses.firstIndex(where: { $0.id == selection }) {
                    CourseDetail(course: $store.courses[i]) {
                        store.courses.removeAll { $0.id == selection }
                        selection = nil
                    }
                } else {
                    Text(store.courses.isEmpty ? "Add a subject to start tracking attendance."
                                               : "Select a subject.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Attendance")
        .toolbar { ToolbarItemGroup { SortMenu(sort: $sort, options: [.name, .none]); ExportMenu() } }
        .sheet(isPresented: $showingAdd) {
            AddCourseSheet { c in
                store.courses.append(c)
                selection = c.id
            }
        }
    }
}

struct CourseDetail: View {
    @Binding var course: Course
    var onDelete: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    TextField("Subject", text: $course.name).font(.title.bold()).textFieldStyle(.plain)
                    Spacer()
                    Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                }
                ProgressView(value: min(Double(course.attended), Double(max(course.required, 1))),
                             total: Double(max(course.required, 1)))
                    .tint(course.reached ? .green : .accentColor)
                HStack {
                    Text("Attended \(course.attended) of \(course.required) required")
                        .font(.headline)
                    Spacer()
                    Stepper("Required: \(course.required)", value: $course.required, in: 1...200)
                        .fixedSize()
                }
                outlookBanner

                HStack(spacing: 16) {
                    countLabel("Attended", course.attended, .green)
                    countLabel("Missed", course.missedCount, .red)
                    countLabel("Still to come", course.upcoming, .secondary)
                    countLabel("Still needed", course.needed, .primary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                    ForEach(course.checks.indices, id: \.self) { i in classBox(i) }
                }
                Text("Click a class to cycle: not yet → ✓ attended → ✗ missed → not yet.")
                    .font(.caption).foregroundStyle(.secondary)

                HStack {
                    Button { course.checks.append(false) } label: { Label("Add class", systemImage: "plus") }
                    Button { course.removeLastClass() } label: {
                        Label("Remove last", systemImage: "minus")
                    }
                    Text("\(course.checks.count) classes total").foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .confirmationDialog("Delete \(course.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    private var outlookColor: Color {
        switch course.outlook.severity { case 2: return .red; case 1: return .orange; default: return .green }
    }

    private var outlookBanner: some View {
        Label(course.outlook.text, systemImage: course.outlook.icon)
            .font(.headline)
            .foregroundStyle(outlookColor)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(outlookColor.opacity(course.outlook.severity == 2 ? 0.16 : 0.1), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(outlookColor.opacity(course.outlook.severity == 2 ? 0.7 : 0), lineWidth: 1))
    }

    private func countLabel(_ title: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.title3.bold()).foregroundStyle(color).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func classBox(_ i: Int) -> some View {
        let state = course.state(i)
        let color: Color = state == .attended ? .green : state == .missed ? .red : .secondary
        return Button { course.cycle(i) } label: {
            VStack(spacing: 2) {
                Image(systemName: state == .attended ? "checkmark" : state == .missed ? "xmark" : "circle.dotted")
                    .font(.system(size: 14, weight: .bold))
                Text("\(i + 1)").font(.caption2).monospacedDigit()
            }
            .foregroundStyle(color)
            .frame(width: 52, height: 44)
            .background(color.opacity(state == .upcoming ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(state == .upcoming ? 0.25 : 0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Class \(i + 1): \(state == .attended ? "attended" : state == .missed ? "missed" : "not yet")")
    }
}

struct AddCourseSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onAdd: (Course) -> Void
    @State private var name = ""
    @State private var required = 10
    @State private var total = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New subject").font(.title2.bold())
            TextField("Subject name", text: $name).textFieldStyle(.roundedBorder)
            Stepper("Minimum attendances required: \(required)", value: $required, in: 1...200)
            Stepper("Total classes (checkboxes): \(total)", value: $total, in: 1...300)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add") {
                    onAdd(Course(name: name.trimmingCharacters(in: .whitespaces),
                                 required: required,
                                 checks: Array(repeating: false, count: max(total, required))))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 380)
    }
}
