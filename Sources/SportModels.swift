import SwiftUI

enum ActivityKind: String, Codable, CaseIterable, Identifiable {
    case pushups, pullups, plank, run, sport
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pushups: return "Push-ups"
        case .pullups: return "Pull-ups"
        case .plank: return "Plank"
        case .run: return "Running"
        case .sport: return "Sports"
        }
    }
    var icon: String {
        switch self {
        case .pushups: return "figure.strengthtraining.functional"
        case .pullups: return "figure.climbing"
        case .plank: return "figure.core.training"
        case .run: return "figure.run"
        case .sport: return "sportscourt"
        }
    }
    var color: Color {
        switch self {
        case .pushups: return .orange
        case .pullups: return .purple
        case .plank: return .teal
        case .run: return .green
        case .sport: return .blue
        }
    }

    /// Total for a group of entries, as text ("75 reps", "3m 20s", "12.40 km", "2h 15m").
    func formatTotal(_ v: Double) -> String {
        switch self {
        case .pushups, .pullups: return "\(Int(v)) reps"
        case .plank: return formatDuration(Int(v))
        case .run: return String(format: "%.2f km", v)
        case .sport: return formatHM(Int(v))
        }
    }

    /// Value used on charts and its unit.
    func chartValue(_ v: Double) -> Double {
        switch self {
        case .pushups, .pullups, .run: return v
        case .plank: return v / 60
        case .sport: return v / 3600
        }
    }
    var chartUnit: String {
        switch self {
        case .pushups, .pullups: return "reps"
        case .plank: return "minutes"
        case .run: return "km"
        case .sport: return "hours"
        }
    }
}

struct Activity: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ActivityKind
    var date: Date
    var reps: Int?          // push-ups, pull-ups
    var seconds: Int?       // plank, run, sport
    var km: Double?         // run
    var sport: String?      // sport name
    var note: String = ""

    static func blank(_ kind: ActivityKind) -> Activity {
        switch kind {
        case .pushups: return Activity(kind: kind, date: Date(), reps: 20)
        case .pullups: return Activity(kind: kind, date: Date(), reps: 8)
        case .plank: return Activity(kind: kind, date: Date(), seconds: 60)
        case .run: return Activity(kind: kind, date: Date(), seconds: 1800, km: 5)
        case .sport: return Activity(kind: kind, date: Date(), seconds: 3600, sport: "")
        }
    }

    /// The number this entry contributes to totals (reps, seconds or km).
    var metric: Double {
        switch kind {
        case .pushups, .pullups: return Double(reps ?? 0)
        case .plank, .sport: return Double(seconds ?? 0)
        case .run: return km ?? 0
        }
    }

    var isValid: Bool {
        switch kind {
        case .pushups, .pullups: return (reps ?? 0) > 0
        case .plank: return (seconds ?? 0) > 0
        case .run: return (km ?? 0) > 0 || (seconds ?? 0) > 0
        case .sport: return !(sport ?? "").trimmingCharacters(in: .whitespaces).isEmpty && (seconds ?? 0) > 0
        }
    }

    /// Minutes:seconds per km, e.g. "5:24 /km".
    var pace: String? {
        guard kind == .run, let km, km > 0, let s = seconds, s > 0 else { return nil }
        let perKm = Int((Double(s) / km).rounded())
        return String(format: "%d:%02d /km", perKm / 60, perKm % 60)
    }

    var summary: String {
        switch kind {
        case .pushups, .pullups: return "\(reps ?? 0) reps"
        case .plank: return formatDuration(seconds ?? 0)
        case .run:
            var parts = [String(format: "%.2f km", km ?? 0)]
            if let s = seconds, s > 0 { parts.append(formatDuration(s)) }
            if let p = pace { parts.append(p) }
            return parts.joined(separator: " · ")
        case .sport: return formatHM(seconds ?? 0)
        }
    }
}
