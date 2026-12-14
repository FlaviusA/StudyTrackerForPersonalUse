import SwiftUI

/// "levelUpYourLife" wordmark for the foot of the sidebar, in the app icon's indigo → teal gradient.
struct AppWordmark: View {
    private let gradient = LinearGradient(
        colors: [Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255),
                 Color(red: 20 / 255, green: 184 / 255, blue: 166 / 255)],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up.right.circle.fill")
                .font(.system(size: 14, weight: .bold))
            (Text("levelUp").font(.system(size: 15, weight: .heavy, design: .rounded))
             + Text("YourLife").font(.system(size: 15, weight: .medium, design: .rounded)))
                .tracking(0.2)
        }
        .foregroundStyle(gradient)
        .shadow(color: Color(red: 20 / 255, green: 184 / 255, blue: 166 / 255).opacity(0.35), radius: 6)
        .accessibilityLabel("levelUpYourLife")
    }
}

/// "v1", "v2", ... from the app's version (MARKETING_VERSION in project.yml), shown above the wordmark.
struct AppVersionLabel: View {
    static let text: String = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "v\(v)"
    }()

    var body: some View {
        Text(Self.text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityLabel("Version \(Self.text.dropFirst())")
    }
}
