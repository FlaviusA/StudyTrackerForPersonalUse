import SwiftUI

enum ListSort: String, CaseIterable, Identifiable {
    case date, name, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .date: return "Date"
        case .name: return "Name"
        case .none: return "None (order added)"
        }
    }
}

/// Toolbar "Sort" menu. `options` limits the choices (e.g. lists without dates).
struct SortMenu: View {
    @Binding var sort: ListSort
    var options: [ListSort] = ListSort.allCases
    var dateLabel = "Date"
    var nameLabel = "Name"

    var body: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(options) { o in
                    Text(o == .date ? dateLabel : o == .name ? nameLabel : o.label).tag(o)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .help("Sort the list")
    }
}
