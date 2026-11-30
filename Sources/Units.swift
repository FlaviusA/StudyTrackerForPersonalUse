import SwiftUI

/// "1h 36m" – hours and minutes only, no seconds.
func formatHM(_ total: Int) -> String {
    let t = max(total, 0)
    if t > 0 && t < 60 { return "<1m" }
    let h = t / 3600, m = (t % 3600) / 60
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
}

/// How stats are displayed. Shared by every stats page via @AppStorage("stats.unit").
enum TimeUnit: String, CaseIterable, Identifiable {
    case hm, hours, minutes, seconds
    var id: String { rawValue }

    var label: String {
        switch self {
        case .hm: return "h & min"
        case .hours: return "Hours"
        case .minutes: return "Minutes"
        case .seconds: return "Seconds"
        }
    }

    /// Unit used on charts.
    var axisName: String {
        switch self {
        case .hm, .hours: return "hours"
        case .minutes: return "minutes"
        case .seconds: return "seconds"
        }
    }

    func format(_ s: Int) -> String {
        switch self {
        case .hm: return formatHM(s)
        case .hours: return Self.number(Double(s) / 3600) + " h"
        case .minutes: return Self.number(Double(s) / 60) + " min"
        case .seconds: return "\(s) s"
        }
    }

    func chartValue(_ s: Int) -> Double {
        switch self {
        case .hm, .hours: return Double(s) / 3600
        case .minutes: return Double(s) / 60
        case .seconds: return Double(s)
        }
    }

    private static func number(_ v: Double) -> String {
        let f = NumberFormatter()
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}

struct UnitPicker: View {
    @AppStorage("stats.unit") private var unit: TimeUnit = .hm
    var body: some View {
        Picker("Show time as", selection: $unit) {
            ForEach(TimeUnit.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(width: 300)
        .help("Choose how time is shown in the stats")
    }
}
