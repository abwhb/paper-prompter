import Foundation
#if os(macOS)
import AppKit
#endif

let sample = """
# HOOK: The confession
I recorded the same intro / **seven times.**
[smile] Then I changed one word.
# HOOK: The question
Would you watch your own first five seconds?
# BLOCK: The experiment
Write two openings.
Read them back to back, / then play them to a friend.
[show: two takes side by side]
(optional) Don’t tell them your favourite.
# ENDING: Ask
Which one made you want to hear the rest?
# ENDING: Challenge
Try it with your next take.
"""

struct Choices: Equatable {
    var hook = 0
    var ending = 0
    var omitted = Set<Int>()
    var optional = true
    var everyHook = false
    var hooksOnly = false
}

struct Script {
    struct Part: Identifiable {
        let id: Int
        let type: String
        let title: String
        var lines = [String]()
    }
    struct Token: Equatable {
        enum Style { case speech, accent, direction, beat }
        var text: String
        var style: Style
        var spoken: Bool { style == .speech || style == .accent }
        var weight: Double {
            if style == .beat { return 0.85 }
            if !spoken { return 0 }
            let digits = text.filter(\.isNumber).count
            return 1 + min(2, Double(max(0, digits - 3)) * 0.32) + (text.count > 12 ? 0.35 : 0)
        }
    }
    struct Paragraph: Equatable {
        let section: String
        let tokens: [Token]
    }
    var parts = [Part]()
    var hooks: [Part] { parts.filter { $0.type == "HOOK" } }
    var endings: [Part] { parts.filter { $0.type == "ENDING" } }
    var blocks: [Part] { parts.filter { $0.type == "BLOCK" } }

    init(_ source: String) {
        for raw in source.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.lowercased().hasPrefix("[show:") else { continue }
            if let match = line.firstMatch(of: #/^#\s*(HOOK|BLOCK|ENDING)\b\s*:?\s*(.*)$/#.ignoresCase()) {
                let type = match.1.uppercased()
                parts.append(Part(id: parts.count, type: type, title: match.2.isEmpty ? type.capitalized : String(match.2)))
                continue
            }
            if parts.isEmpty { parts.append(Part(id: 0, type: "BLOCK", title: "Script")) }
            parts[parts.count - 1].lines.append(line)
        }
    }

    func selected(_ choice: Choices, directions: Bool) -> [Paragraph] {
        var list = choice.everyHook ? hooks : Array(hooks.dropFirst(hooks.indices.contains(choice.hook) ? choice.hook : 0).prefix(1))
        if !choice.hooksOnly || hooks.isEmpty {
            list += blocks.filter { !choice.omitted.contains($0.id) }
            list += endings.dropFirst(endings.indices.contains(choice.ending) ? choice.ending : 0).prefix(1)
        }
        var result = [Paragraph]()
        for part in list {
            for var line in part.lines {
                if let optional = line.firstMatch(of: #/^\(optional[^)]*\)\s*/#.ignoresCase()) {
                    if !choice.optional { continue }
                    line.removeSubrange(optional.range)
                }
                var tokens = [Token]()
                var accent = false
                for match in line.matches(of: #/\[[^\]]*\]|[^\s\[]+|\[/#) {
                    var word = String(match.output)
                    if word.hasPrefix("[") && word.hasSuffix("]") {
                        if directions && !word.lowercased().hasPrefix("[show:") {
                            tokens.append(Token(text: String(word.dropFirst().dropLast()), style: .direction))
                        }
                    } else if word == "/" {
                        tokens.append(Token(text: "/", style: .beat))
                    } else {
                        if word.hasPrefix("**") { accent = true; word.removeFirst(2) }
                        let closes = word.contains("**")
                        word = word.replacingOccurrences(of: "**", with: "")
                        if !word.isEmpty { tokens.append(Token(text: word, style: accent ? .accent : .speech)) }
                        if closes { accent = false }
                    }
                }
                if !tokens.isEmpty {
                    let name = part.type == "BLOCK" ? part.title : "\(part.type.capitalized) · \(part.title)"
                    result.append(Paragraph(section: name, tokens: tokens))
                }
            }
        }
        return result
    }
}

#if os(macOS)
struct ReaderOptions: Codable, Equatable {
    var size = 46.0
    var speed = 140.0
    var column = 81.0
    var eye = 33.0
    var spacing = 1.35
    var mirror = false
    var directions = true
    var countdown = true
    var autoScroll = true
    var behind = false
    var typeface = "Rounded"
    var camera = ""
    var microphone = ""
    var audioOnly = false
    var folder = ""
    var font: NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        if typeface == "System" { return base }
        let design: NSFontDescriptor.SystemDesign = typeface == "Serif" ? .serif : .rounded
        return NSFont(descriptor: base.fontDescriptor.withDesign(design) ?? base.fontDescriptor, size: size) ?? base
    }
}

struct Layout {
    struct Line {
        var runs = [Script.Token]()
        var section: String
        var start: Double
        var duration: Double = 0
        var width: CGFloat = 0
    }
    var rows = [Line]()
    var total: Double = 0
    var words: Int = 0
    var font: NSFont
    var gap: CGFloat
    init(_ parts: [Script.Paragraph], width: CGFloat, options: ReaderOptions) {
        font = options.font
        gap = " ".size(withAttributes: [.font: font]).width
        for paragraph in parts {
            var line = Line(section: paragraph.section, start: total)
            for token in paragraph.tokens {
                let widthNeeded = token.text.size(withAttributes: [.font: Self.face(token, font)]).width
                if !line.runs.isEmpty && line.width + gap + widthNeeded > width {
                    line.duration = max(0.6, line.duration)
                    rows.append(line)
                    total += line.duration
                    line = Line(section: paragraph.section, start: total)
                }
                line.width += (line.runs.isEmpty ? 0 : gap) + widthNeeded
                line.runs.append(token)
                line.duration += token.weight
                if token.spoken { words += 1 }
            }
            if !line.runs.isEmpty {
                line.duration = max(0.6, line.duration)
                rows.append(line)
                total += line.duration
            }
        }
    }
    static func face(_ token: Script.Token, _ font: NSFont) -> NSFont {
        token.style == .direction ? .systemFont(ofSize: font.pointSize * 0.55, weight: .medium) : font
    }
    func index(at position: Double) -> Int {
        var lo = 0, hi = rows.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if rows[mid].start <= position { lo = mid + 1 } else { hi = mid }
        }
        return max(0, lo - 1)
    }
}

func clockText(_ seconds: Double) -> String {
    let n = max(0, Int(seconds))
    return String(format: "%d:%02d", n / 60, n % 60)
}
#endif
