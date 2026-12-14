import SwiftUI

/// Hours / minutes / seconds input bound to a total number of seconds.
struct DurationPicker: View {
    @Binding var seconds: Int
    var showSeconds = true
    var showHours = true

    private func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }

    private var h: Binding<Int> {
        Binding(get: { seconds / 3600 },
                set: { seconds = clamp($0, 0...99) * 3600 + seconds % 3600 })
    }
    private var m: Binding<Int> {
        Binding(get: { showHours ? (seconds % 3600) / 60 : seconds / 60 },
                set: { seconds = showHours
                        ? (seconds / 3600) * 3600 + clamp($0, 0...59) * 60 + seconds % 60
                        : clamp($0, 0...99) * 60 + seconds % 60 })
    }
    private var s: Binding<Int> {
        Binding(get: { seconds % 60 },
                set: { seconds = (seconds / 60) * 60 + clamp($0, 0...59) })
    }

    var body: some View {
        HStack(spacing: 14) {
            if showHours { unit(h, "h", 0...99) }
            // Without an hours field, minutes go up to 99 so nothing is hidden.
            unit(m, "m", showHours ? 0...59 : 0...99)
            if showSeconds { unit(s, "s", 0...59) }
        }
    }

    private func unit(_ b: Binding<Int>, _ label: String, _ range: ClosedRange<Int>) -> some View {
        HStack(spacing: 4) {
            TextField("", value: b, format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 50)
            Text(label).foregroundStyle(.secondary).fixedSize().padding(.leading, 4)
            Stepper("", value: b, in: range).labelsHidden().padding(.leading, 2)
        }
    }
}
