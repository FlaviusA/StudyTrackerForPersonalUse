import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: WorkoutTemplate?
    @State private var isNew = false
    @State private var logged: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save a routine once, then log the whole thing with one click. Each exercise is added to its own page (Push-ups, Plank, …).")
                    .font(.callout).foregroundStyle(.secondary)
                if store.templates.isEmpty {
                    Text("No workouts yet.").foregroundStyle(.secondary)
                }
                ForEach(store.templates) { t in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.name).font(.headline)
                            ForEach(t.items) { item in
                                Label(item.summary, systemImage: item.kind.icon)
                                    .font(.callout).foregroundStyle(item.kind.color)
                            }
                        }
                        Spacer()
                        Button {
                            store.logActivities(t.activities(at: Date()))
                            logged = "Logged “\(t.name)” (\(t.items.count) exercise\(t.items.count == 1 ? "" : "s"))."
                        } label: { Label("Log now", systemImage: "checkmark.circle.fill") }
                        .buttonStyle(.borderedProminent)
                        .disabled(t.items.isEmpty)
                        Button { isNew = false; editing = t } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                        Button(role: .destructive) { store.templates.removeAll { $0.id == t.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                    .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
                Button { newTemplate() } label: { Label("New workout", systemImage: "plus") }
            }
            .padding()
        }
        .navigationTitle("Workouts")
        .toolbar { ToolbarItem { Button { newTemplate() } label: { Label("New workout", systemImage: "plus") } } }
        .sheet(item: $editing) { t in
            TemplateSheet(template: t, isNew: isNew, knownSports: store.knownSports) { saved in
                if let i = store.templates.firstIndex(where: { $0.id == saved.id }) { store.templates[i] = saved } else { store.templates.append(saved) }
            }
        }
        .alert(logged ?? "", isPresented: Binding(get: { logged != nil }, set: { if !$0 { logged = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func newTemplate() {
        isNew = true
        editing = WorkoutTemplate(name: "", items: [.blank(.pushups)])
    }
}

struct TemplateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var template: WorkoutTemplate
    let isNew: Bool
    var knownSports: [String]
    var onSave: (WorkoutTemplate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New workout" : "Edit workout").font(.title2.bold())
            TextField("Name (e.g. Morning routine)", text: $template.name).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach($template.items) { $item in
                        TemplateItemRow(item: $item, knownSports: knownSports) {
                            template.items.removeAll { $0.id == item.id }
                        }
                    }
                }
            }
            .frame(minHeight: 120, maxHeight: 320)
            Menu {
                ForEach(ActivityKind.allCases) { k in
                    Button { template.items.append(.blank(k)) } label: { Label(k.title, systemImage: k.icon) }
                }
            } label: { Label("Add exercise", systemImage: "plus") }
            .fixedSize()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add" : "Save") {
                    template.name = template.name.trimmingCharacters(in: .whitespaces)
                    onSave(template); dismiss()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return)
                .disabled(template.name.trimmingCharacters(in: .whitespaces).isEmpty || template.items.isEmpty)
            }
        }
        .padding(20).frame(width: 640)
    }
}

struct TemplateItemRow: View {
    @Binding var item: TemplateItem
    var knownSports: [String]
    var onRemove: () -> Void

    private var reps: Binding<Int> { Binding(get: { item.reps ?? 0 }, set: { item.reps = max($0, 0) }) }
    private var seconds: Binding<Int> { Binding(get: { item.seconds ?? 0 }, set: { item.seconds = max($0, 0) }) }
    private var km: Binding<Double> { Binding(get: { item.km ?? 0 }, set: { item.km = max($0, 0) }) }
    private var sport: Binding<String> { Binding(get: { item.sport ?? "" }, set: { item.sport = $0 }) }

    var body: some View {
        HStack(spacing: 10) {
            Label(item.kind.title, systemImage: item.kind.icon).foregroundStyle(item.kind.color).frame(width: 110, alignment: .leading)
            if item.usesSets {
                Stepper("\(item.sets) set\(item.sets == 1 ? "" : "s") ×", value: $item.sets, in: 1...20).fixedSize()
            }
            switch item.kind {
            case .pushups, .pullups:
                TextField("", value: reps, format: .number).textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing).frame(width: 56)
                Text("reps").foregroundStyle(.secondary)
            case .plank:
                DurationPicker(seconds: seconds)
            case .run:
                TextField("", value: km, format: .number.precision(.fractionLength(0...2))).textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing).frame(width: 60)
                Text("km").foregroundStyle(.secondary)
                DurationPicker(seconds: seconds)
            case .sport:
                TextField("Sport", text: sport).textFieldStyle(.roundedBorder).frame(width: 120)
                if !knownSports.isEmpty {
                    Menu {
                        ForEach(knownSports, id: \.self) { s in Button(s) { sport.wrappedValue = s } }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 30)
                }
                DurationPicker(seconds: seconds, showSeconds: false)
            }
            Spacer()
            Button(role: .destructive, action: onRemove) { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
        }
        .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Personal-record cards for the Sport overview.
struct RecordsGrid: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let records = store.personalRecords()
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Personal records", systemImage: "trophy.fill").font(.headline).foregroundStyle(.yellow)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], spacing: 10) {
                    ForEach(records) { r in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(r.title, systemImage: r.kind.icon).font(.caption).foregroundStyle(r.kind.color)
                            Text(r.display).font(.title3.bold()).monospacedDigit()
                            Text(r.date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }
}
