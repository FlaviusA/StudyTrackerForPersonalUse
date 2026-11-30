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
                        if c.reached { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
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
                if course.reached {
                    Label("Minimum attendance reached!", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green).font(.headline)
                } else {
                    Text("\(course.required - course.attended) more to reach the minimum")
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                    ForEach(course.checks.indices, id: \.self) { i in
                        Toggle(isOn: $course.checks[i]) { Text("\(i + 1)").monospacedDigit() }
                            .toggleStyle(.checkbox)
                    }
                }

                HStack {
                    Button { course.checks.append(false) } label: { Label("Add class", systemImage: "plus") }
                    Button { if !course.checks.isEmpty { course.checks.removeLast() } } label: {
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
