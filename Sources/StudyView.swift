import SwiftUI

struct StudyView: View {
    @EnvironmentObject var store: Store
    @State private var date = Date()
    @State private var subject = ""
    @State private var seconds = 3600
    @State private var notes = ""
    @State private var editing: StudySession?
    @AppStorage("sort.study") private var sort: ListSort = .date

    /// Date: one section per day (newest first). Name: one section per subject (A–Z). None: order added.
    private var sections: [(title: String, items: [StudySession])] {
        switch sort {
        case .date:
            let cal = Calendar.current
            let dict = Dictionary(grouping: store.sessions) { cal.startOfDay(for: $0.date) }
            return dict.keys.sorted(by: >).map {
                ($0.formatted(date: .complete, time: .omitted), dict[$0]!.sorted { $0.date > $1.date })
            }
        case .name:
            let dict = Dictionary(grouping: store.sessions, by: \.subject)
            return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map {
                ($0, dict[$0]!.sorted { $0.date > $1.date })
            }
        case .none:
            return [("In order added", store.sessions)]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            form.padding()
            Divider()
            if store.sessions.isEmpty {
                Spacer()
                Text("No study sessions yet. Add your first one above.")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(sections, id: \.title) { group in
                        Section {
                            ForEach(group.items) { s in row(s) }
                        } header: {
                            HStack {
                                Text(group.title)
                                Spacer()
                                Text(formatHM(group.items.map(\.seconds).reduce(0, +)))
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Study Log")
        .toolbar { ToolbarItem { SortMenu(sort: $sort, nameLabel: "Subject name") } }
        .sheet(item: $editing) { session in
            EditSessionSheet(session: session, subjects: store.knownSubjects) { updated in
                if let i = store.sessions.firstIndex(where: { $0.id == updated.id }) {
                    store.sessions[i] = updated
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DatePicker("Started", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .fixedSize()
                TextField("What did you study?", text: $subject)
                    .textFieldStyle(.roundedBorder)
                if !store.knownSubjects.isEmpty {
                    Menu {
                        ForEach(store.knownSubjects, id: \.self) { s in
                            Button(s) { subject = s }
                        }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).frame(width: 30)
                }
            }
            HStack {
                Text("Duration")
                DurationPicker(seconds: $seconds, showSeconds: false)
                TextField("Notes (optional)", text: $notes)
                    .textFieldStyle(.roundedBorder)
                Button("Add session", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(subject.trimmingCharacters(in: .whitespaces).isEmpty || seconds == 0)
                    .keyboardShortcut(.return)
            }
        }
    }

    private func row(_ s: StudySession) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(s.subject).font(.headline)
                Text(s.date.formatted(date: sort == .date ? .omitted : .abbreviated, time: .shortened) + (s.notes.isEmpty ? "" : " · \(s.notes)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(formatHM(s.seconds)).monospacedDigit()
            Button { editing = s } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless).help("Edit session")
            Button(role: .destructive) {
                store.sessions.removeAll { $0.id == s.id }
            } label: { Image(systemName: "trash") }
            .buttonStyle(.borderless)
        }
    }

    private func add() {
        store.sessions.append(StudySession(date: date,
                                           subject: subject.trimmingCharacters(in: .whitespaces),
                                           seconds: seconds, notes: notes))
        subject = ""; notes = ""
    }
}

struct EditSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var session: StudySession
    var subjects: [String]
    var onSave: (StudySession) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit session").font(.title2.bold())
            DatePicker("Started", selection: $session.date, displayedComponents: [.date, .hourAndMinute])
            HStack {
                TextField("Subject", text: $session.subject).textFieldStyle(.roundedBorder)
                Menu {
                    ForEach(subjects, id: \.self) { s in Button(s) { session.subject = s } }
                } label: { Image(systemName: "list.bullet") }
                .menuStyle(.borderlessButton).frame(width: 30)
            }
            HStack { Text("Duration"); DurationPicker(seconds: $session.seconds, showSeconds: false) }
            TextField("Notes (optional)", text: $session.notes).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    session.subject = session.subject.trimmingCharacters(in: .whitespaces)
                    onSave(session)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return)
                .disabled(session.subject.trimmingCharacters(in: .whitespaces).isEmpty || session.seconds == 0)
            }
        }
        .padding(20).frame(width: 460)
    }
}
