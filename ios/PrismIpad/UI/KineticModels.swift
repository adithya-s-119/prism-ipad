import SwiftUI
import Foundation
import PrismKit

/// Word-by-word kinetic lyric presentation styles, ported from Dot-Play's Immersive mode.
enum KineticStyle: String, CaseIterable, Identifiable, Equatable {
    case edit
    case lens
    case dust
    case typewriter
    case fade
    case cascade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .edit: return "Edit"
        case .lens: return "Lens"
        case .dust: return "Dust"
        case .typewriter: return "Typewriter"
        case .fade: return "Fade"
        case .cascade: return "Cascade"
        }
    }
}

/// The saved style choice: Auto lets the song's mood pick, otherwise a fixed style.
enum KineticStyleChoice: String, CaseIterable, Identifiable, Equatable {
    case auto
    case edit
    case lens
    case dust
    case typewriter
    case fade
    case cascade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .edit: return "Edit"
        case .lens: return "Lens"
        case .dust: return "Dust"
        case .typewriter: return "Typewriter"
        case .fade: return "Fade"
        case .cascade: return "Cascade"
        }
    }

    var style: KineticStyle? {
        switch self {
        case .auto: return nil
        case .edit: return .edit
        case .lens: return .lens
        case .dust: return .dust
        case .typewriter: return .typewriter
        case .fade: return .fade
        case .cascade: return .cascade
        }
    }
}

/// Visual moods for kinetic lyrics (Dot-Play songMood.ts): each one carries typography,
/// a default kinetic style, accent fallback, motion intensity and grain amount.
enum KineticMood: String, CaseIterable, Identifiable, Equatable {
    case hiphop
    case romantic
    case rock
    case pop
    case electronic
    case indie
    case desi
    case sufi

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hiphop: return "Hip hop"
        case .romantic: return "Romantic"
        case .rock: return "Rock"
        case .pop: return "Pop"
        case .electronic: return "Electronic"
        case .indie: return "Indie"
        case .desi: return "Desi"
        case .sufi: return "Sufi"
        }
    }

    var style: KineticStyle {
        switch self {
        case .hiphop: return .edit
        case .romantic: return .fade
        case .rock: return .edit
        case .pop: return .lens
        case .electronic: return .lens
        case .indie: return .typewriter
        case .desi: return .lens
        case .sufi: return .edit
        }
    }

    var accent: Color {
        switch self {
        case .hiphop: return Color(red: 1.0, green: 207.0 / 255.0, blue: 63.0 / 255.0)
        case .romantic: return Color(red: 1.0, green: 143.0 / 255.0, blue: 163.0 / 255.0)
        case .rock: return Color(red: 1.0, green: 77.0 / 255.0, blue: 90.0 / 255.0)
        case .pop: return Color(red: 1.0, green: 92.0 / 255.0, blue: 205.0 / 255.0)
        case .electronic: return Color(red: 60.0 / 255.0, green: 242.0 / 255.0, blue: 1.0)
        case .indie: return Color(red: 181.0 / 255.0, green: 217.0 / 255.0, blue: 156.0 / 255.0)
        case .desi: return Color(red: 1.0, green: 179.0 / 255.0, blue: 71.0 / 255.0)
        case .sufi: return Color(red: 1.0, green: 215.0 / 255.0, blue: 160.0 / 255.0)
        }
    }

    var isUpper: Bool {
        switch self {
        case .hiphop, .rock, .electronic: return true
        default: return false
        }
    }

    var isItalic: Bool {
        self == .romantic
    }

    var isSerif: Bool {
        switch self {
        case .romantic, .desi, .sufi: return true
        default: return false
        }
    }

    var isMonospaced: Bool {
        self == .indie
    }

    var isCondensed: Bool {
        self == .hiphop || self == .rock
    }

    var weight: Font.Weight {
        switch self {
        case .hiphop: return .black
        case .romantic: return .medium
        case .rock: return .bold
        case .pop: return .semibold
        case .electronic: return .medium
        case .indie: return .regular
        case .desi: return .regular
        case .sufi: return .regular
        }
    }

    var heavyWeight: Font.Weight {
        switch self {
        case .hiphop: return .black
        case .romantic: return .semibold
        case .rock: return .black
        case .pop: return .black
        case .electronic: return .heavy
        case .indie: return .bold
        case .desi: return .bold
        case .sufi: return .semibold
        }
    }

    var motion: Double {
        switch self {
        case .hiphop: return 0.8
        case .romantic: return 0.35
        case .rock: return 0.7
        case .pop: return 0.6
        case .electronic: return 0.6
        case .indie: return 0.3
        case .desi: return 0.55
        case .sufi: return 0.2
        }
    }

    var grain: Double {
        switch self {
        case .hiphop: return 0.08
        case .romantic: return 0.07
        case .rock: return 0.14
        case .pop: return 0.03
        case .electronic: return 0.05
        case .indie: return 0.12
        case .desi: return 0.05
        case .sufi: return 0.07
        }
    }

    var layouts: [KineticLayout] {
        switch self {
        case .hiphop: return [.hero, .side, .stack]
        case .romantic: return [.stack]
        case .rock: return [.hero, .stair, .stack]
        case .pop: return [.stack]
        case .electronic: return [.split, .stair, .stack]
        case .indie: return [.ladder, .stack]
        case .desi: return [.stack]
        case .sufi: return [.stack]
        }
    }

    var texture: KineticTexture {
        switch self {
        case .romantic, .electronic, .sufi: return .glow
        case .rock: return .halftone
        default: return .none
        }
    }

    /// Backdrop colour treatment while kinetic lyrics are on screen.
    var backdropSaturation: Double {
        switch self {
        case .hiphop: return 0.45
        case .romantic: return 0.8
        case .rock: return 0.15
        case .pop: return 1.25
        case .electronic: return 1.5
        case .indie: return 0.6
        case .desi: return 1.1
        case .sufi: return 0.8
        }
    }

    var backdropBrightness: Double {
        switch self {
        case .hiphop: return 0.70
        case .romantic: return 0.90
        case .rock: return 1.0
        case .sufi: return 0.85
        default: return 1.0
        }
    }

    var backdropContrast: Double {
        switch self {
        case .rock, .electronic: return 1.15
        default: return 1.0
        }
    }

    var backdropSepia: Double {
        switch self {
        case .romantic: return 0.15
        case .indie: return 0.2
        case .sufi: return 0.3
        default: return 0
        }
    }

    func font(size: CGFloat, heavy: Bool) -> Font {
        let chosen = heavy ? heavyWeight : weight
        var font: Font
        if isMonospaced {
            font = .system(size: size, weight: chosen, design: .monospaced)
        } else if isSerif {
            font = .system(size: size, weight: chosen, design: .serif)
        } else {
            font = .system(size: size, weight: chosen)
        }
        if isCondensed {
            font = font.width(.condensed)
        }
        if isItalic {
            font = font.italic()
        }
        return font
    }
}

/// How a word arrives on an Edit card (Dot-Play's kineticMotion entrance pool).
enum KineticEntrance {
    case cut
    case slam
    case punch
    case rise
    case snap
    case soft
    case drop
    case zoom
    case skew
    case flip
    case stretch
}

/// The transform an entrance applies to a word at progress 0..1 (1 = landed).
struct KineticEntrancePose {
    var opacity: Double = 1
    var offsetX: CGFloat = 0
    var offsetY: CGFloat = 0
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    var rotation: Double = 0
    var rotationX: Double = 0
}

enum KineticLayout: String, Equatable {
    case hero
    case side
    case stack
    case stair
    case split
    case ladder
}

enum KineticTexture {
    case none
    case halftone
    case glow
}

/// One sung word (or a whole-line row for line-synced songs) on the kinetic timeline.
struct KineticWord: Identifiable, Equatable {
    let id: Int
    let text: String
    let start: TimeInterval
    let end: TimeInterval
    let lineIndex: Int
    let isFirst: Bool
    let isLast: Bool
    let isLineUnit: Bool
    let isIndic: Bool

    var duration: TimeInterval { max(end - start, 0.05) }
}

enum KineticTier: Equatable {
    case hero
    case main
    case small
}

struct KineticRow: Identifiable, Equatable {
    let id: Int
    let from: Int
    let to: Int
    let chars: CGFloat
    let tier: KineticTier
    let heavy: Bool
}

struct KineticCard: Identifiable, Equatable {
    let id: Int
    let from: Int
    let to: Int
    let lineIndex: Int
    let layout: KineticLayout
    let align: Int
    let shift: Int
    let tilt: Bool
    let hero: Int
    let ghost: Int
    let rows: [KineticRow]
    let energy: Double
}

/// One lyric line grouped for Cascade's cube faces.
struct KineticLine: Identifiable, Equatable {
    let id: Int
    let lineIndex: Int
    let from: Int
    let to: Int
    let start: TimeInterval
    let end: TimeInterval
    let hero: Int
    let rows: [KineticRow]
    let turn: TimeInterval
}

struct KineticInterlude: Equatable {
    enum Kind: Equatable {
        case intro
        case instrumental
    }

    let kind: Kind
    let progress: Double
    let endsAt: TimeInterval
    let nextLine: String
}

/// Pure timeline maths ported from Dot-Play's kineticWords.ts / kineticMotion.ts / interlude.ts.
enum KineticTimeline {
    static let introMin: TimeInterval = 2.0
    static let breakMin: TimeInterval = 3.0
    static let leadOut: TimeInterval = 0.4
    static let settle: TimeInterval = 0.6
    static let pauseBreak: TimeInterval = 0.6

    static let fillerWords: Set<String> = [
        "the", "a", "an", "and", "or", "but", "i", "to", "of", "in", "on", "at", "it", "is",
        "my", "me", "you", "we", "so", "oh", "la", "na", "yeah", "uh", "im", "i'm", "ka", "ki",
        "ke", "ko", "se", "hai", "ho", "toh", "bhi"
    ]

    private static let instrumentalSet = CharacterSet(charactersIn: " \n\t♪♫♩♬")

    static func isIndic(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0900...0x0DFF, 0x0A80...0x0AFF, 0x0B80...0x0BFF:
                return true
            default:
                return false
            }
        }
    }

    static func letterCount(_ text: String) -> Int {
        text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
    }

    static func isFiller(_ text: String) -> Bool {
        let bare = text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }
        if letterCount(bare) <= 2 { return true }
        return fillerWords.contains(bare)
    }

    static func glyphUnits(_ text: String) -> CGFloat {
        var units: CGFloat = 0
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let wide = (value >= 0x1100 && value <= 0x11FF)
                || (value >= 0x2E80 && value <= 0xA4CF)
                || (value >= 0xAC00 && value <= 0xD7AF)
                || (value >= 0xF900 && value <= 0xFAFF)
                || (value >= 0xFE30 && value <= 0xFE4F)
                || (value >= 0xFF00 && value <= 0xFF60)
                || (value >= 0xFFE0 && value <= 0xFFE6)
            units += wide ? 1.55 : 1.0
        }
        return max(units, 1)
    }

    static func hash32(_ index: Int, _ text: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5 ^ UInt32(truncatingIfNeeded: index)
        for unit in text.utf16 {
            hash ^= UInt32(unit)
            hash = hash &* 0x0100_0193
        }
        return hash
    }

    static func lineOnly(_ lyrics: Lyrics) -> Bool {
        !lyrics.synced.contains { !$0.isBackground && $0.hasTimedParts }
    }

    // MARK: Word builders

    static func buildWords(from lyrics: Lyrics, lineOnly: Bool) -> [KineticWord] {
        let lines = lyrics.synced
        var raw: [(text: String, start: TimeInterval, end: TimeInterval, line: Int, first: Bool, last: Bool, unit: Bool)] = []
        for (lineIndex, line) in lines.enumerated() where !line.isBackground {
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  trimmed.unicodeScalars.contains(where: { !instrumentalSet.contains($0) }) else { continue }
            if lineOnly {
                let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                guard !tokens.isEmpty else { continue }
                let count = trimmed.count <= 18 ? 1 : (trimmed.count <= 36 ? 2 : 3)
                let rows = balancedRows(tokens: tokens, count: count)
                let end = (line.endTime ?? (line.time + 2)) > line.time ? (line.endTime ?? (line.time + 2)) : line.time + 2
                for (k, row) in rows.enumerated() {
                    raw.append((
                        row,
                        line.time + Double(k) * 0.06,
                        end,
                        lineIndex,
                        k == 0,
                        k == rows.count - 1,
                        true
                    ))
                }
            } else if !line.parts.isEmpty {
                let parts = line.parts
                let marksBreaks = parts.dropFirst().contains { $0.text.hasPrefix(" ") || $0.text.hasPrefix("\t") }
                var lineWords: [(text: String, start: TimeInterval, end: TimeInterval)] = []
                for part in parts {
                    let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty { continue }
                    let start = part.time
                    let end = part.endTime > part.time ? part.endTime : part.time + 0.3
                    if marksBreaks,
                       let lastIndex = lineWords.indices.last,
                       !(part.text.hasPrefix(" ") || part.text.hasPrefix("\t")) {
                        lineWords[lastIndex].text += text
                        lineWords[lastIndex].end = max(lineWords[lastIndex].end, end)
                        continue
                    }
                    lineWords.append((text, start, end))
                }
                if !lineWords.isEmpty {
                    for (index, word) in lineWords.enumerated() {
                        raw.append((
                            word.text,
                            word.start,
                            word.end,
                            lineIndex,
                            index == 0,
                            index == lineWords.count - 1,
                            false
                        ))
                    }
                }
            } else {
                let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                guard !tokens.isEmpty else { continue }
                let rawSpan = (line.endTime ?? (line.time + 2)) - line.time
                let span = rawSpan <= 0 ? 2 : rawSpan
                let count = Double(tokens.count)
                for (index, token) in tokens.enumerated() {
                    raw.append((
                        token,
                        line.time + span * Double(index) / count,
                        line.time + span * Double(index + 1) / count,
                        lineIndex,
                        index == 0,
                        index == tokens.count - 1,
                        false
                    ))
                }
            }
        }
        raw.sort { $0.start < $1.start }
        return raw.enumerated().map { index, item in
            KineticWord(
                id: index,
                text: item.text,
                start: item.start,
                end: max(item.end, item.start + 0.05),
                lineIndex: item.line,
                isFirst: item.first,
                isLast: item.last,
                isLineUnit: item.unit,
                isIndic: isIndic(item.text)
            )
        }
    }

    private static func balancedRows(tokens: [String], count: Int) -> [String] {
        let rows = min(count, tokens.count)
        if rows <= 1 { return [tokens.joined(separator: " ")] }
        func join(_ a: Int, _ b: Int) -> String { tokens[a..<b].joined(separator: " ") }
        func score(_ parts: [String]) -> Int {
            let lengths = parts.map(\.count)
            let longest = lengths.max() ?? 0
            let spread = lengths.reduce(0) { $0 + $1 * $1 }
            return longest * 10_000 + spread
        }
        var best: [String] = []
        var bestScore = Int.max
        if rows == 2 {
            for i in 1..<tokens.count {
                let parts = [join(0, i), join(i, tokens.count)]
                let s = score(parts)
                if s < bestScore {
                    bestScore = s
                    best = parts
                }
            }
            return best
        }
        for i in 1..<tokens.count {
            if i + 1 >= tokens.count { break }
            for j in (i + 1)..<tokens.count {
                let parts = [join(0, i), join(i, j), join(j, tokens.count)]
                let s = score(parts)
                if s < bestScore {
                    bestScore = s
                    best = parts
                }
            }
        }
        return best.isEmpty ? [tokens.joined(separator: " ")] : best
    }

    // MARK: Cards

    static func buildCards(words: [KineticWord], mood: KineticMood) -> [KineticCard] {
        guard !words.isEmpty else { return [] }
        let n = words.count
        // Accent score per word (Dot-Play's j. accent score).
        let durations = words.map { $0.end - $0.start }.sorted()
        let songRef = durations.isEmpty ? 0.5 : durations[durations.count / 2]
        var lineRefs: [Int: Double] = [:]
        let grouped = Dictionary(grouping: words.indices, by: { words[$0].lineIndex })
        for (line, indices) in grouped {
            if indices.count < 3 {
                lineRefs[line] = songRef
            } else {
                let ds = indices.map { words[$0].end - words[$0].start }.sorted()
                lineRefs[line] = ds[ds.count / 2]
            }
        }
        var accent = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let word = words[i]
            if isFiller(word.text) { continue }
            let dur = word.end - word.start
            let ref = lineRefs[word.lineIndex] ?? songRef
            var score = 0.0
            if dur >= 1.6 * ref && dur >= 0.45 { score += 0.5 }
            if word.isFirst { score += 0.3 }
            if word.isLast { score += 0.2 }
            if letterCount(word.text) >= 7 { score += 0.15 }
            if i > 0 && word.start - words[i - 1].end > 1.5 { score += 0.3 }
            accent[i] = score
        }

        // Energy per word from local onset gaps, simplified from Dot-Play's smoothed rate.
        var energy = [Double](repeating: 0.5, count: n)
        for i in 0..<n {
            let nextStart = i + 1 < n ? words[i + 1].start : words[i].end
            let gap = max(0.12, nextStart - words[i].start)
            let rate = 1.0 / min(max(gap, 0.12), 1.5)
            energy[i] = min(1, max(0, (rate - 1.0) / 3.0))
        }

        var cards: [KineticCard] = []
        var recentLayouts: [KineticLayout] = []
        var prevAlign = 1

        func closeCard(_ from: Int, _ to: Int) {
            var hero = -1
            var ghost = from
            for i in from...to {
                if accent[i] >= 0.5 {
                    let better = hero < 0
                        || accent[i] > accent[hero]
                        || (accent[i] == accent[hero] && (words[i].end - words[i].start) > (words[hero].end - words[hero].start))
                    if better { hero = i }
                }
                if letterCount(words[i].text) > letterCount(words[ghost].text) { ghost = i }
            }
            let h = hash32(from, words[from].text)
            let count = to - from + 1

            var candidates: [KineticLayout] = [.stack]
            if hero >= 0 && count <= 3 { candidates.append(.hero) }
            if count >= 3 && count <= 5 { candidates.append(contentsOf: [.ladder, .stair]) }
            if count >= 4 { candidates.append(.split) }
            if hero >= 0 && count >= 3 && glyphUnits(words[hero].text) <= 10 { candidates.append(.side) }

            let preferred = mood.layouts
            let layout: KineticLayout
            if hero >= 0 && count <= 2 && !recentLayouts.contains(.hero) && preferred.contains(.hero) {
                layout = .hero
            } else {
                let pool = candidates.filter { !recentLayouts.contains($0) }
                var effective = pool.isEmpty ? candidates : pool
                let fresh = effective.filter { preferred.contains($0) }
                let any = candidates.filter { preferred.contains($0) }
                if !fresh.isEmpty {
                    effective = fresh
                } else if !any.isEmpty {
                    effective = any
                }
                layout = effective[Int(h) % effective.count]
            }
            recentLayouts.append(layout)
            if recentLayouts.count > 2 { recentLayouts.removeFirst() }

            var align = (prevAlign + 1 + Int(h % 2)) % 3
            if layout == .side && align == 1 {
                align = (h >> 7) % 2 == 0 ? 0 : 2
            }
            prevAlign = align

            let rows = buildRows(words: words, from: from, to: to, hero: hero, layout: layout)
            cards.append(KineticCard(
                id: cards.count,
                from: from,
                to: to,
                lineIndex: words[from].lineIndex,
                layout: layout,
                align: align,
                shift: Int((h >> 3) % 3),
                tilt: hero >= 0 && (h >> 5) % 4 == 0,
                hero: hero,
                ghost: hero >= 0 ? hero : ghost,
                rows: rows,
                energy: energy[from]
            ))
        }

        func capFor(_ i: Int) -> Int {
            let e = energy[i]
            if e < 0.35 { return 3 }
            if e < 0.7 { return 4 }
            return 6
        }

        var from = 0
        var cap = capFor(0)
        if n > 1 {
            for i in 1..<n {
                let size = i - from
                let full = size >= cap && !(size == cap && words[i].isLast && accent[i] < 0.5)
                if words[i].lineIndex != words[i - 1].lineIndex
                    || words[i].start - words[i - 1].end > pauseBreak
                    || (accent[i - 1] >= 0.5 && size >= 2)
                    || full {
                    closeCard(from, i - 1)
                    from = i
                    cap = capFor(i)
                }
            }
        }
        closeCard(from, n - 1)
        return cards
    }

    static func buildRows(words: [KineticWord], from: Int, to: Int, hero: Int, layout: KineticLayout) -> [KineticRow] {
        guard from <= to, words.indices.contains(from), words.indices.contains(to) else { return [] }
        var rows: [KineticRow] = []
        if layout == .ladder || layout == .stair {
            for i in from...to {
                let isHero = i == hero
                let filler = isFiller(words[i].text)
                let tier: KineticTier = isHero ? .hero : (filler ? .small : .main)
                let heavy = isHero ? true : (tier == .main && hash32(i, words[i].text) % 2 == 0)
                rows.append(KineticRow(
                    id: i,
                    from: i,
                    to: i,
                    chars: max(1, glyphUnits(words[i].text)),
                    tier: tier,
                    heavy: heavy
                ))
            }
            return rows
        }
        let maxPerRow = (to - from + 1) <= 4 ? 2 : 3
        func close(_ a: Int, _ b: Int, _ chars: CGFloat) {
            var allFiller = true
            for i in a...b where !isFiller(words[i].text) {
                allFiller = false
                break
            }
            let tier: KineticTier = layout == .hero ? .small : (allFiller ? .small : .main)
            rows.append(KineticRow(
                id: a,
                from: a,
                to: b,
                chars: max(1, chars),
                tier: tier,
                heavy: tier == .main && hash32(a, words[a].text) % 2 == 0
            ))
        }
        var open = -1
        var chars: CGFloat = 0
        for i in from...to {
            if i == hero {
                if open >= 0 { close(open, i - 1, chars) }
                open = -1
                rows.append(KineticRow(
                    id: i,
                    from: i,
                    to: i,
                    chars: max(1, glyphUnits(words[i].text)),
                    tier: .hero,
                    heavy: true
                ))
                continue
            }
            let len = glyphUnits(words[i].text)
            if open >= 0 && (i - open >= maxPerRow || chars + 1 + len > 14) {
                close(open, i - 1, chars)
                open = -1
            }
            if open < 0 {
                open = i
                chars = len
            } else {
                chars += 1 + len
            }
        }
        if open >= 0 { close(open, to, chars) }
        return rows
    }

    // MARK: Lines (Cascade)

    static func buildLines(words: [KineticWord], cards: [KineticCard]) -> [KineticLine] {
        guard !words.isEmpty else { return [] }
        var lines: [KineticLine] = []
        var grouped: [(line: Int, from: Int, to: Int)] = []
        var start = 0
        for i in 1..<words.count {
            if words[i].lineIndex != words[i - 1].lineIndex {
                grouped.append((words[start].lineIndex, start, i - 1))
                start = i
            }
        }
        grouped.append((words[start].lineIndex, start, words.count - 1))

        for (index, group) in grouped.enumerated() {
            var hero = -1
            for i in group.from...group.to {
                if isFiller(words[i].text) { continue }
                if hero < 0 || letterCount(words[i].text) > letterCount(words[hero].text) {
                    hero = i
                }
            }
            if hero < 0 { hero = group.from }
            let rows = buildRows(words: words, from: group.from, to: group.to, hero: hero, layout: .stack)
            let lineStart = words[group.from].start
            let lineEnd = words[group.to].end
            let turn = min(max(0.22 * (lineEnd - lineStart), 0.16), 0.5)
            lines.append(KineticLine(
                id: index,
                lineIndex: group.line,
                from: group.from,
                to: group.to,
                start: lineStart,
                end: lineEnd,
                hero: hero,
                rows: rows,
                turn: turn
            ))
        }
        return lines
    }

    // MARK: Helpers

    static func activeWordIndex(_ words: [KineticWord], time: TimeInterval) -> Int {
        var active = -1
        for (index, word) in words.enumerated() {
            if word.start <= time {
                active = index
            } else {
                break
            }
        }
        return active
    }

    static func wordProgress(_ word: KineticWord, time: TimeInterval) -> Double {
        let duration = max(word.end - word.start, 0.05)
        return min(1, max(0, (time - word.start) / duration))
    }

    static func cardIndex(_ cards: [KineticCard], activeWord: Int) -> Int {
        guard activeWord >= 0 else { return -1 }
        return cards.firstIndex { activeWord >= $0.from && activeWord <= $0.to } ?? -1
    }

    static func interludeAt(_ words: [KineticWord], time: TimeInterval) -> KineticInterlude? {
        guard let first = words.first else { return nil }
        if time < first.start {
            if first.start >= introMin {
                let end = first.start - leadOut
                if time < end {
                    return KineticInterlude(
                        kind: .intro,
                        progress: min(1, max(0, time / max(end, 0.001))),
                        endsAt: end,
                        nextLine: words.filter { $0.lineIndex == first.lineIndex }.map(\.text).joined(separator: " ")
                    )
                }
            }
            return nil
        }
        let active = activeWordIndex(words, time: time)
        guard active >= 0, active + 1 < words.count else { return nil }
        let current = words[active]
        let next = words[active + 1]
        let gap = next.start - current.end
        guard gap >= breakMin else { return nil }
        let start = current.end + settle
        let end = next.start - leadOut
        if time >= start && time < end {
            return KineticInterlude(
                kind: .instrumental,
                progress: min(1, max(0, (time - start) / max(end - start, 0.001))),
                endsAt: end,
                nextLine: words.filter { $0.lineIndex == next.lineIndex }.map(\.text).joined(separator: " ")
            )
        }
        return nil
    }

    static func isShapedScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= 0x0590 && v <= 0x08FF)
                || (v >= 0x0900 && v <= 0x0DFF)
                || (v >= 0x0E00 && v <= 0x0EFF)
                || (v >= 0x1000 && v <= 0x109F)
        }
    }

    static func entrance(for mood: KineticMood, word: KineticWord, isHero: Bool) -> KineticEntrance {
        if isHero { return .snap }
        let pool: [KineticEntrance]
        switch mood {
        case .hiphop: pool = [.cut, .slam, .stretch, .zoom, .drop]
        case .romantic: pool = [.soft, .rise, .flip]
        case .rock: pool = [.slam, .punch, .drop, .skew, .cut]
        case .pop: pool = [.punch, .rise, .zoom, .drop, .flip]
        case .electronic: pool = [.cut, .stretch, .skew, .zoom]
        case .indie: pool = [.soft, .rise, .cut]
        case .desi: pool = [.punch, .rise, .zoom, .drop, .slam]
        case .sufi: pool = [.soft, .rise]
        }
        let h = hash32(word.id, word.text)
        return pool[Int(h) % pool.count]
    }

    static func entranceDuration(_ entrance: KineticEntrance) -> TimeInterval {
        switch entrance {
        case .cut: return 0.06
        case .snap: return 0.24
        case .soft: return 0.42
        case .stretch, .zoom: return 0.16
        case .slam, .punch, .rise, .drop, .skew, .flip: return 0.22
        }
    }

    static func entranceProgress(_ entrance: KineticEntrance, time: TimeInterval, word: KineticWord) -> Double {
        let duration = entranceDuration(entrance)
        let lead = entrance == .cut ? 0.03 : min(0.09, duration * 0.42)
        let elapsed = time - (word.start - lead)
        return min(1, max(0, elapsed / max(duration, 0.01)))
    }

    static func entrancePose(
        _ entrance: KineticEntrance,
        progress p: Double,
        fontSize: CGFloat,
        direction: CGFloat,
        reduceMotion: Bool
    ) -> KineticEntrancePose {
        if reduceMotion || p >= 1 {
            return KineticEntrancePose()
        }
        let inv: CGFloat = CGFloat(1 - p)
        switch entrance {
        case .cut:
            return KineticEntrancePose(opacity: p > 0 ? 1 : 0)
        case .slam:
            return KineticEntrancePose(
                opacity: 0.25 + 0.75 * p,
                offsetX: direction * inv * fontSize * 0.55,
                scaleX: 1 + 0.25 * inv
            )
        case .punch:
            return KineticEntrancePose(
                opacity: 0.25 + 0.75 * p,
                scaleX: 1 + 0.45 * inv * inv,
                scaleY: 1 + 0.45 * inv * inv
            )
        case .rise:
            return KineticEntrancePose(
                opacity: 0.15 + 0.85 * p,
                offsetY: inv * fontSize * 0.85
            )
        case .snap:
            return KineticEntrancePose(
                opacity: 0.2 + 0.8 * p,
                offsetY: inv * fontSize * 0.12,
                scaleX: 1 + 0.28 * inv,
                scaleY: 1 + 0.28 * inv,
                rotation: -8 * Double(inv)
            )
        case .soft:
            return KineticEntrancePose(
                opacity: 0.3 + 0.7 * p,
                offsetY: inv * fontSize * 0.18,
                scaleX: 0.96 + 0.04 * CGFloat(p),
                scaleY: 0.96 + 0.04 * CGFloat(p)
            )
        case .drop:
            return KineticEntrancePose(
                opacity: 0.2 + 0.8 * p,
                offsetY: -inv * fontSize * 0.65
            )
        case .zoom:
            let s = 0.25 + 0.75 * CGFloat(p)
            return KineticEntrancePose(
                opacity: min(1, 0.25 + 1.5 * p),
                scaleX: s,
                scaleY: s
            )
        case .skew:
            return KineticEntrancePose(
                opacity: 0.25 + 0.75 * p,
                offsetX: direction * inv * fontSize * 0.45,
                rotation: Double(direction) * -12 * Double(inv)
            )
        case .flip:
            return KineticEntrancePose(
                opacity: 0.25 + 0.75 * p,
                offsetY: inv * fontSize * 0.15,
                rotationX: -80 * Double(inv)
            )
        case .stretch:
            return KineticEntrancePose(
                opacity: 0.25 + 0.75 * p,
                scaleX: 1 + 0.25 * inv,
                scaleY: max(0.08, CGFloat(p))
            )
        }
    }

    /// Mood from title/artist keywords, then delivery speed, like Dot-Play's auto mood.
    static func resolveMood(track: Track, words: [KineticWord], override: KineticMood?) -> KineticMood {
        if let override { return override }
        let haystack = "\(track.title) \(track.artist) \(track.album ?? "")".lowercased()
        let hints: [(KineticMood, [String])] = [
            (.sufi, ["sufi", "qawwali", "ghazal", "bhajan", "kirtan", "devotional"]),
            (.hiphop, ["rap", "hip hop", "hip-hop", "trap", "drill", "gangsta"]),
            (.electronic, ["remix", "edm", "techno", "house", "trance", "synthwave", "dubstep", "dnb"]),
            (.rock, ["rock", "metal", "punk", "grunge", "hardcore"]),
            (.indie, ["indie", "lofi", "lo-fi", "acoustic", "folk", "ambient"]),
            (.desi, ["bollywood", "hindi", "punjabi", "tamil", "telugu", "bhangra", "desi", "filmi"]),
            (.romantic, ["love", "romantic", "ballad", "slow jam"]),
            (.pop, ["pop", "dance", "k-pop"])
        ]
        for (mood, keywords) in hints where keywords.contains(where: { haystack.contains($0) }) {
            return mood
        }
        guard !words.isEmpty else { return .pop }
        let indic = words.filter(\.isIndic).count
        if indic * 2 > words.count { return .desi }
        let span = (words.last?.end ?? 0) - (words.first?.start ?? 0)
        if span > 0 {
            let rate = Double(words.count) / span
            if rate >= 2.8 { return .hiphop }
            if rate < 1.3 { return .romantic }
        }
        return .pop
    }
}

/// Per-track mood overrides persisted in UserDefaults (Dot-Play's mood overrides store).
enum KineticMoodStore {
    private static let key = "kineticMoodOverrides"

    static func override(for videoId: String) -> KineticMood? {
        guard let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: String],
              let raw = dict[videoId] else { return nil }
        return KineticMood(rawValue: raw)
    }

    static func setOverride(_ mood: KineticMood?, for videoId: String) {
        var dict = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        if let mood {
            dict[videoId] = mood.rawValue
        } else {
            dict.removeValue(forKey: videoId)
        }
        UserDefaults.standard.set(dict, forKey: key)
    }
}

/// Deterministic RNG for dust particles and film grain.
struct KineticSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
