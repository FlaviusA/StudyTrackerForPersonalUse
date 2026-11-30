import Foundation
import AppKit
import Vision

/// Reads Instagram / TikTok / Facebook times from a Screen Time screenshot (Mac or iPhone) using on-device text recognition.
enum ScreenshotImport {
    struct Found: Identifiable, Equatable {
        var id = UUID()
        var app: String
        var seconds: Int
        var include = true
    }

    static let targets: [(name: String, keyword: String)] = [
        ("Instagram", "instagram"), ("TikTok", "tiktok"), ("Facebook", "facebook"),
    ]

    private static let durationPattern =
        #"(?:(\d+)\s*(?:hours?|hrs?|h)\s*)?(?:(\d+)\s*(?:minutes?|mins?|m)\s*)?(?:(\d+)\s*(?:seconds?|secs?|s))?\s*$"#

    /// Parses "1h 10m", "37m", "3 hr 8 min", "45s". `wholeString` requires the text to be only a duration.
    static func parseDuration(_ text: String, wholeString: Bool = true) -> Int? {
        let t = text.lowercased().trimmingCharacters(in: .whitespaces)
        let pattern = (wholeString ? "^\\s*" : "(?:^|\\s)") + durationPattern
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func group(_ i: Int) -> Int? {
            guard let r = Range(m.range(at: i), in: t) else { return nil }
            return Int(t[r])
        }
        let h = group(1), mi = group(2), s = group(3)
        if h == nil && mi == nil && s == nil { return nil }
        return (h ?? 0) * 3600 + (mi ?? 0) * 60 + (s ?? 0)
    }

    static func cgImage(from url: URL) -> CGImage? {
        NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static func cgImageFromPasteboard() -> CGImage? {
        let pb = NSPasteboard.general
        // A file copied in Finder (⌘C) puts the file AND its icon on the clipboard.
        // Use the file itself first, otherwise we'd read the icon.
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for url in urls { if let img = cgImage(from: url) { return img } }
        }
        // A screenshot copied straight to the clipboard (⌃⇧⌘4) is raw image data.
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pb.data(forType: type), let img = NSImage(data: data) {
                return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        }
        return nil
    }

    static func recognize(_ image: CGImage) throws -> [Found] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])

        struct Line { let text: String; let box: CGRect }
        let lines: [Line] = (request.results ?? []).compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string else { return nil }
            return Line(text: text, box: obs.boundingBox)
        }

        var best: [String: Int] = [:]
        for target in targets {
            for line in lines where line.text.lowercased().contains(target.keyword) {
                var candidates: [Int] = []
                // Time written in the same text block, e.g. "Instagram 3h 8m".
                if let d = parseDuration(line.text, wholeString: false), d > 0 { candidates.append(d) }
                // Time in a separate block on the same row, to the right of the name.
                let rowTolerance = max(line.box.height, 0.01) * 0.7
                let sameRow = lines.filter { other in
                    other.box != line.box &&
                    abs(other.box.midY - line.box.midY) < rowTolerance &&
                    other.box.minX > line.box.minX
                }
                if let nearest = sameRow
                    .compactMap({ o -> (Int, CGFloat)? in
                        guard let d = parseDuration(o.text), d > 0 else { return nil }
                        return (d, o.box.minX - line.box.maxX)
                    })
                    .min(by: { abs($0.1) < abs($1.1) }) {
                    candidates.append(nearest.0)
                } else {
                    // iPhone layout: the time sits on the line just below the name (next to the usage bar).
                    // Vision boxes have their origin at the bottom, so "below" means a smaller y.
                    let maxGap = max(line.box.height, 0.01) * 1.6
                    let below = lines.compactMap { o -> (Int, CGFloat)? in
                        guard o.box != line.box, o.box.midY < line.box.midY,
                              o.box.minX >= line.box.minX - 0.03,
                              let d = parseDuration(o.text), d > 0 else { return nil }
                        let gap = line.box.minY - o.box.maxY
                        guard gap < maxGap else { return nil }
                        // Prefer the time nearest the name, so a different column further right loses.
                        return (d, gap + abs(o.box.minX - line.box.minX) * 0.5)
                    }
                    if let first = below.min(by: { $0.1 < $1.1 }) { candidates.append(first.0) }
                }
                if let m = candidates.max() { best[target.name] = max(best[target.name] ?? 0, m) }
            }
        }
        return targets.compactMap { t in best[t.name].map { Found(app: t.name, seconds: $0) } }
    }
}
