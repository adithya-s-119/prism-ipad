import Foundation

/// A timed piece of a lyric line: a word, a syllable or a short phrase.
/// `text` may end with a trailing space when the source separates tokens with whitespace.
public struct LyricPart: Equatable, Hashable, Sendable {
    public let time: TimeInterval
    public let endTime: TimeInterval
    public let text: String

    public init(time: TimeInterval, endTime: TimeInterval, text: String) {
        self.time = time
        self.endTime = endTime
        self.text = text
    }

    public var duration: TimeInterval { max(0, endTime - time) }
}

public struct LyricLine: Equatable, Hashable, Sendable {
    public let time: TimeInterval
    public let text: String
    public let endTime: TimeInterval?
    /// Word/syllable timing when the source provides it (empty for line-synced lyrics).
    public let parts: [LyricPart]
    /// True for overlapping background-vocal / sub-lyric lines (TTML `ttm:role="x-bg"`).
    public let isBackground: Bool

    public init(
        time: TimeInterval,
        text: String,
        endTime: TimeInterval? = nil,
        parts: [LyricPart] = [],
        isBackground: Bool = false
    ) {
        self.time = time
        self.text = text
        self.endTime = endTime
        self.parts = parts
        self.isBackground = isBackground
    }

    public var hasTimedParts: Bool { !parts.isEmpty }
}

public struct Lyrics: Equatable, Hashable, Sendable {
    public let synced: [LyricLine]
    public let plain: String?
    /// Provider label shown in the player (e.g. "lrc.red", "LRCLIB").
    public let source: String?

    public init(synced: [LyricLine] = [], plain: String? = nil, source: String? = nil) {
        self.synced = synced
        self.plain = plain
        self.source = source
    }

    public var isSynced: Bool { !synced.isEmpty }
    public var hasTimedParts: Bool { synced.contains { $0.hasTimedParts } }
}

// MARK: - Shared text helpers

enum LyricParsingSupport {
    static func normalizeWhitespace(_ value: String) -> String {
        value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func collapseWhitespacePreservingEdges(_ value: String) -> String {
        let collapsed = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return collapsed
    }

    /// Trims and collapses part texts, attaching a single trailing space to tokens separated by
    /// whitespace in the source so the karaoke renderer can wrap tokens without guessing spacing.
    static func normalizedParts(_ raw: [(text: String, start: TimeInterval, end: TimeInterval)]) -> [LyricPart] {
        var result: [LyricPart] = []
        var pendingLeadingSpace = false
        for item in raw {
            let collapsed = collapseWhitespacePreservingEdges(item.text)
            guard !collapsed.isEmpty else { continue }
            let hadLeading = collapsed.hasPrefix(" ")
            let hadTrailing = collapsed.hasSuffix(" ")
            let cleaned = collapsed.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else {
                if hadTrailing { pendingLeadingSpace = true }
                continue
            }
            if hadLeading || pendingLeadingSpace {
                if let lastIndex = result.indices.last {
                    let previous = result[lastIndex]
                    if !previous.text.hasSuffix(" ") {
                        result[lastIndex] = LyricPart(
                            time: previous.time,
                            endTime: previous.endTime,
                            text: previous.text + " "
                        )
                    }
                }
            }
            pendingLeadingSpace = false
            let start = max(0, item.start)
            let end = max(start, item.end)
            result.append(LyricPart(time: start, endTime: end, text: cleaned + (hadTrailing ? " " : "")))
        }
        if let last = result.popLast() {
            var trimmed = last.text
            while trimmed.hasSuffix(" ") { trimmed.removeLast() }
            result.append(LyricPart(time: last.time, endTime: last.endTime, text: trimmed))
        }
        return result
    }
}

// MARK: - LRC / enhanced LRC

public enum LRCParser {
    private static let timestampPattern = #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    private static let offsetPattern = #"\[offset:\s*([+-]?\d+)\s*\]"#
    private static let wordStampPattern = #"<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>"#

    public static func parse(_ raw: String) -> Lyrics {
        var offsetSeconds: TimeInterval = 0
        if let offsetRegex = try? NSRegularExpression(pattern: offsetPattern, options: [.caseInsensitive]),
           let match = offsetRegex.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)),
           match.numberOfRanges >= 2,
           let milliseconds = Int((raw as NSString).substring(with: match.range(at: 1))) {
            offsetSeconds = Double(milliseconds) / 1000.0
        }

        guard let timestampRegex = try? NSRegularExpression(pattern: timestampPattern) else {
            return Lyrics()
        }
        let offsetRegex = try? NSRegularExpression(pattern: offsetPattern, options: [.caseInsensitive])

        var indexed: [(index: Int, line: LyricLine)] = []
        var plainLines: [String] = []
        var counter = 0

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = timestampRegex.matches(in: line, range: fullRange)

            var text = line
            if let offsetRegex = offsetRegex {
                text = offsetRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
            }

            if matches.isEmpty {
                let remainder = text.trimmingCharacters(in: .whitespaces)
                if !remainder.isEmpty {
                    plainLines.append(remainder)
                }
                continue
            }

            let textWithoutTimestamps = timestampRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(location: 0, length: (text as NSString).length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespaces)
            if textWithoutTimestamps.isEmpty { continue }

            for match in matches {
                guard match.numberOfRanges >= 3,
                      let minutes = Int(nsLine.substring(with: match.range(at: 1))),
                      let seconds = Int(nsLine.substring(with: match.range(at: 2))) else {
                    continue
                }
                var fraction: TimeInterval = 0
                if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    if let value = Double(digits) {
                        fraction = value / pow(10.0, Double(digits.count))
                    }
                }
                let parsed = Double(minutes) * 60.0 + Double(seconds) + fraction
                let time = max(0, parsed + offsetSeconds)
                indexed.append((counter, makeLine(text: textWithoutTimestamps, time: time, offset: offsetSeconds)))
                counter += 1
            }
        }

        let sorted = indexed.sorted { lhs, rhs in
            if lhs.line.time != rhs.line.time { return lhs.line.time < rhs.line.time }
            return lhs.index < rhs.index
        }.map(\.line)

        let plain = plainLines.isEmpty ? nil : plainLines.joined(separator: "\n")
        return Lyrics(synced: sorted, plain: plain)
    }

    /// Handles enhanced LRC (`<mm:ss.xx>` word stamps inside a line) as well as plain lines.
    private static func makeLine(text: String, time: TimeInterval, offset: TimeInterval) -> LyricLine {
        guard let regex = try? NSRegularExpression(pattern: wordStampPattern) else {
            return LyricLine(time: time, text: text)
        }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: text, range: full)
        guard !matches.isEmpty else {
            return LyricLine(time: time, text: text)
        }
        var stamps: [(range: NSRange, time: TimeInterval)] = []
        for match in matches {
            guard match.numberOfRanges >= 3,
                  let minutes = Int(ns.substring(with: match.range(at: 1))),
                  let seconds = Int(ns.substring(with: match.range(at: 2))) else { continue }
            var fraction: TimeInterval = 0
            if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                let digits = ns.substring(with: match.range(at: 3))
                if let value = Double(digits) {
                    fraction = value / pow(10.0, Double(digits.count))
                }
            }
            let stampTime = Double(minutes) * 60.0 + Double(seconds) + fraction + offset
            stamps.append((match.range, max(0, stampTime)))
        }
        guard !stamps.isEmpty else {
            return LyricLine(time: time, text: text)
        }

        var segments: [(text: String, start: TimeInterval, end: TimeInterval)] = []
        let prefixRange = NSRange(location: 0, length: stamps[0].range.location)
        let prefix = ns.substring(with: prefixRange)
        if !prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            segments.append((prefix, time, stamps[0].time))
        }
        for (index, stamp) in stamps.enumerated() {
            let startIndex = stamp.range.location + stamp.range.length
            let endIndex = index + 1 < stamps.count ? stamps[index + 1].range.location : ns.length
            guard startIndex <= endIndex else { continue }
            let segment = ns.substring(with: NSRange(location: startIndex, length: endIndex - startIndex))
            guard !segment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let start = stamp.time
            let end: TimeInterval
            if index + 1 < stamps.count {
                end = max(start + 0.05, stamps[index + 1].time)
            } else {
                let cleaned = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                end = start + min(2.5, max(0.35, Double(cleaned.count) * 0.28))
            }
            segments.append((segment, start, end))
        }
        let parts = LyricParsingSupport.normalizedParts(segments)
        let stripped = regex.stringByReplacingMatches(in: text, range: full, withTemplate: "")
        let lineText = LyricParsingSupport.normalizeWhitespace(stripped)
        guard !parts.isEmpty else {
            return LyricLine(time: time, text: lineText)
        }
        let textFromParts = parts.map(\.text).joined().trimmingCharacters(in: .whitespaces)
        return LyricLine(
            time: time,
            text: textFromParts.isEmpty ? lineText : textFromParts,
            endTime: nil,
            parts: parts
        )
    }
}

// MARK: - TTML (Apple / lrc.red / Better Lyrics style)

public enum TTMLParser {
    public static func parse(_ xml: String, source: String? = nil) -> Lyrics {
        parseDocument(xml, source: source).lyrics
    }

    /// Parses TTML and also returns the body duration (`dur`), used to reject lyrics from a
    /// different edition/version of a track.
    public static func parseDocument(_ xml: String, source: String? = nil) -> (lyrics: Lyrics, duration: TimeInterval?) {
        guard let data = xml.data(using: .utf8) else { return (Lyrics(), nil) }
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        _ = parser.parse()
        let duration = delegate.bodyDuration
        let sorted = delegate.finishedLines.enumerated().sorted { lhs, rhs in
            if lhs.element.time != rhs.element.time { return lhs.element.time < rhs.element.time }
            if lhs.element.isBackground != rhs.element.isBackground {
                return !lhs.element.isBackground
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }.filter { !$0.text.isEmpty }
        guard !sorted.isEmpty, hasPlausibleTiming(sorted) else { return (Lyrics(), duration) }
        return (Lyrics(synced: sorted, plain: nil, source: source), duration)
    }

    /// Rejects obviously corrupt timing data (for example lrc.red files where every line is
    /// clustered at one timestamp with ~10 ms durations) so the caller can fall back to another
    /// lyrics provider instead of showing a broken, unsynced list.
    static func hasPlausibleTiming(_ lines: [LyricLine]) -> Bool {
        let count = lines.count
        if count >= 4 {
            let durations = lines.compactMap { line -> TimeInterval? in
                guard let end = line.endTime, end > line.time else { return nil }
                return end - line.time
            }
            if durations.count >= max(3, count / 2) {
                let sortedDurations = durations.sorted()
                let median = sortedDurations[sortedDurations.count / 2]
                if median < 0.12 { return false }
            }
        }
        if count >= 6 {
            let span = (lines.last?.time ?? 0) - (lines.first?.time ?? 0)
            if span < 1.5 { return false }
        }
        let parts = lines.flatMap(\.parts)
        if parts.count >= 8 {
            let ultraShort = parts.filter { $0.endTime - $0.time < 0.025 }.count
            if Double(ultraShort) / Double(parts.count) > 0.4 { return false }
        }
        return true
    }

    /// Parses TTML timing values: `"12.345"`, `"0:12.345"`, `"1:02.500"`, `"00:01:02.5"`,
    /// plus `"1234ms"` and `"12.5s"` forms used by some providers.
    public static func parseTime(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("ms") {
            return Double(String(trimmed.dropLast(2))).map { $0 / 1000.0 }
        }
        if trimmed.hasSuffix("s") {
            return Double(String(trimmed.dropLast(1)))
        }
        let parts = trimmed.replacingOccurrences(of: ",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
            .map(String.init)
        guard (1...3).contains(parts.count) else { return nil }
        guard let seconds = Double(parts[parts.count - 1]) else { return nil }
        if parts.count == 1 { return seconds }
        guard let minutes = Double(parts[parts.count - 2]) else { return nil }
        var total = minutes * 60 + seconds
        if parts.count == 3 {
            guard let hours = Double(parts[0]) else { return nil }
            total += hours * 3600
        }
        return total
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        struct Token {
            let text: String
            let start: TimeInterval?
            let end: TimeInterval?
        }

        final class SpanState {
            let start: TimeInterval?
            let end: TimeInterval?
            let isSkipped: Bool
            let isContainer: Bool
            var text = ""
            var containsTimedChild = false

            init(start: TimeInterval?, end: TimeInterval?, isSkipped: Bool, isContainer: Bool = false) {
                self.start = start
                self.end = end
                self.isSkipped = isSkipped
                self.isContainer = isContainer
            }

            var isTimed: Bool { start != nil && end != nil }
        }

        final class BackgroundLineState {
            let start: TimeInterval?
            let end: TimeInterval?
            let fallbackStart: TimeInterval
            let fallbackEnd: TimeInterval
            var tokens: [Token] = []

            init(start: TimeInterval?, end: TimeInterval?, fallbackStart: TimeInterval, fallbackEnd: TimeInterval) {
                self.start = start
                self.end = end
                self.fallbackStart = fallbackStart
                self.fallbackEnd = fallbackEnd
            }
        }

        struct LineState {
            let start: TimeInterval
            let end: TimeInterval
            let isBackground: Bool
            var tokens: [Token] = []
        }

        private var spanStack: [SpanState] = []
        private var backgroundSpanStack: [SpanState] = []
        private var backgroundLine: BackgroundLineState?
        private var paragraphBackground = false
        private var lineStack: [LineState] = []
        private var inBody = false
        private(set) var bodyDuration: TimeInterval?
        private(set) var finishedLines: [LyricLine] = []

        private func localName(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
        }

        private func attribute(_ name: String, in attributes: [String: String]) -> String? {
            if let direct = attributes[name] { return direct }
            for (key, value) in attributes where localName(key) == name.lowercased() {
                return value
            }
            return nil
        }

        private func role(in attributes: [String: String]) -> String {
            (attribute("role", in: attributes) ?? "").lowercased()
        }

        private func isBackgroundRole(_ value: String) -> Bool {
            value.contains("bg") || value.contains("background")
        }

        private func isNonVocalRole(_ value: String) -> Bool {
            value.contains("translation") || value.contains("roman")
        }

        private func appendText(_ string: String) {
            guard !lineStack.isEmpty else { return }
            if let background = backgroundLine {
                if backgroundSpanStack.count > 1 {
                    if let top = backgroundSpanStack.last, !top.isSkipped {
                        top.text += string
                    }
                } else {
                    appendBackgroundPlain(string, to: background)
                }
                return
            }
            if let top = spanStack.last {
                if !top.isSkipped {
                    top.text += string
                }
            } else {
                appendPlain(string)
            }
        }

        private func appendBackgroundPlain(_ string: String, to background: BackgroundLineState) {
            guard !string.isEmpty else { return }
            if let last = background.tokens.last, last.start == nil, last.end == nil {
                background.tokens[background.tokens.count - 1] = Token(
                    text: last.text + string,
                    start: nil,
                    end: nil
                )
            } else {
                background.tokens.append(Token(text: string, start: nil, end: nil))
            }
        }

        private func appendPlain(_ string: String) {
            guard !lineStack.isEmpty, !string.isEmpty else { return }
            guard !spanStack.contains(where: { $0.isSkipped }) else { return }
            let index = lineStack.count - 1
            guard !lineStack[index].isBackground else { return }
            if let last = lineStack[index].tokens.last, last.start == nil, last.end == nil {
                lineStack[index].tokens[lineStack[index].tokens.count - 1] = Token(
                    text: last.text + string,
                    start: nil,
                    end: nil
                )
            } else {
                lineStack[index].tokens.append(Token(text: string, start: nil, end: nil))
            }
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String]
        ) {
            let name = localName(elementName)
            switch name {
            case "body":
                inBody = true
                if let raw = attribute("dur", in: attributeDict),
                   let value = TTMLParser.parseTime(raw) {
                    bodyDuration = value
                }
            case "p":
                guard inBody else { return }
                let start = TTMLParser.parseTime(attribute("begin", in: attributeDict) ?? "") ?? 0
                let end = TTMLParser.parseTime(attribute("end", in: attributeDict) ?? "") ?? start
                let bg = isBackgroundRole(role(in: attributeDict))
                lineStack.append(
                    LineState(start: max(0, start), end: max(start, end), isBackground: bg)
                )
                if bg, backgroundLine == nil {
                    paragraphBackground = true
                    backgroundLine = BackgroundLineState(
                        start: start,
                        end: end,
                        fallbackStart: start,
                        fallbackEnd: end
                    )
                    backgroundSpanStack = [SpanState(start: start, end: end, isSkipped: false, isContainer: true)]
                }
            case "span":
                guard !lineStack.isEmpty else { return }
                let roleValue = role(in: attributeDict)
                let start = TTMLParser.parseTime(attribute("begin", in: attributeDict) ?? "")
                let end = TTMLParser.parseTime(attribute("end", in: attributeDict) ?? "")
                if backgroundLine == nil, isBackgroundRole(roleValue) {
                    let parent = lineStack[lineStack.count - 1]
                    backgroundLine = BackgroundLineState(
                        start: start,
                        end: end,
                        fallbackStart: parent.start,
                        fallbackEnd: parent.end
                    )
                    backgroundSpanStack = [SpanState(start: start, end: end, isSkipped: false, isContainer: true)]
                    return
                }
                if backgroundLine != nil {
                    let skipped = isNonVocalRole(roleValue)
                        || (backgroundSpanStack.last?.isSkipped ?? false)
                    backgroundSpanStack.append(SpanState(start: start, end: end, isSkipped: skipped))
                    return
                }
                let skipped = isNonVocalRole(roleValue) || spanStack.contains { $0.isSkipped }
                spanStack.append(SpanState(start: start, end: end, isSkipped: skipped))
            case "br":
                guard !lineStack.isEmpty else { return }
                appendText(" ")
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard !lineStack.isEmpty else { return }
            appendText(string)
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard !lineStack.isEmpty else { return }
            if let text = String(data: CDATABlock, encoding: .utf8) {
                appendText(text)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let name = localName(elementName)
            switch name {
            case "span":
                if let background = backgroundLine {
                    guard let span = backgroundSpanStack.popLast() else { return }
                    if backgroundSpanStack.isEmpty {
                        finalizeBackground()
                        return
                    }
                    guard !span.isSkipped else { return }
                    let parent = backgroundSpanStack.last
                    if span.isTimed, !span.containsTimedChild, let start = span.start, let end = span.end {
                        background.tokens.append(
                            Token(text: span.text, start: max(0, start), end: max(start, end))
                        )
                        parent?.containsTimedChild = true
                    } else if span.containsTimedChild {
                        parent?.containsTimedChild = true
                    } else if let parent, !parent.isContainer {
                        parent.text += span.text
                    } else {
                        appendBackgroundPlain(span.text, to: background)
                    }
                    return
                }
                guard !lineStack.isEmpty, let span = spanStack.popLast() else { return }
                let index = lineStack.count - 1
                guard !span.isSkipped, !lineStack[index].isBackground else { return }
                if let parent = spanStack.last {
                    if span.isTimed, !span.containsTimedChild, let start = span.start, let end = span.end {
                        lineStack[index].tokens.append(
                            Token(text: span.text, start: max(0, start), end: max(start, end))
                        )
                        parent.containsTimedChild = true
                    } else if span.containsTimedChild {
                        parent.containsTimedChild = true
                    } else if !parent.isSkipped {
                        parent.text += span.text
                    }
                } else {
                    if span.isTimed, !span.containsTimedChild, let start = span.start, let end = span.end {
                        lineStack[index].tokens.append(
                            Token(text: span.text, start: max(0, start), end: max(start, end))
                        )
                    } else if !span.containsTimedChild {
                        appendPlain(span.text)
                    }
                }
            case "p":
                if paragraphBackground {
                    finalizeBackground()
                    paragraphBackground = false
                    _ = lineStack.popLast()
                    return
                }
                if backgroundLine != nil {
                    finalizeBackground()
                }
                guard let state = lineStack.popLast() else { return }
                guard !state.isBackground else { return }
                finalize(state)
            case "body":
                inBody = false
            default:
                break
            }
        }

        private func finalizeBackground() {
            guard let background = backgroundLine else { return }
            backgroundLine = nil
            backgroundSpanStack.removeAll()
            guard !background.tokens.isEmpty else { return }
            let timedStarts = background.tokens.compactMap { $0.start }
            let timedEnds = background.tokens.compactMap { $0.end }
            let start = background.start ?? timedStarts.min() ?? background.fallbackStart
            let end = background.end ?? timedEnds.max() ?? background.fallbackEnd
            let state = LineState(
                start: max(0, start),
                end: max(start, end),
                isBackground: true,
                tokens: background.tokens
            )
            finalize(state)
        }

        private struct NormalizedToken {
            var text: String
            var start: TimeInterval?
            var end: TimeInterval?
        }

        private func finalize(_ state: LineState) {
            guard !state.tokens.isEmpty else { return }
            let hasTimed = state.tokens.contains { $0.start != nil && $0.end != nil }
            var normalized: [NormalizedToken] = []
            var pendingSpace = false
            for token in state.tokens {
                let collapsed = LyricParsingSupport.collapseWhitespacePreservingEdges(token.text)
                guard !collapsed.isEmpty else { continue }
                let hadLeading = collapsed.hasPrefix(" ")
                let hadTrailing = collapsed.hasSuffix(" ")
                let cleaned = collapsed.trimmingCharacters(in: .whitespaces)
                if cleaned.isEmpty {
                    if hadLeading || hadTrailing { pendingSpace = true }
                    continue
                }
                if hadLeading || pendingSpace {
                    if let lastIndex = normalized.indices.last, !normalized[lastIndex].text.hasSuffix(" ") {
                        normalized[lastIndex].text += " "
                    }
                }
                pendingSpace = false
                normalized.append(
                    NormalizedToken(
                        text: cleaned + (hadTrailing ? " " : ""),
                        start: token.start,
                        end: token.end
                    )
                )
            }
            guard !normalized.isEmpty else { return }
            if let lastIndex = normalized.indices.last {
                while normalized[lastIndex].text.hasSuffix(" ") {
                    normalized[lastIndex].text.removeLast()
                }
            }
            let fullText = normalized.map(\.text).joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fullText.isEmpty else { return }

            var parts: [LyricPart] = []
            if hasTimed {
                for index in normalized.indices where normalized[index].start == nil || normalized[index].end == nil {
                    var previousEnd: TimeInterval?
                    if index > 0 {
                        for previous in stride(from: index - 1, through: 0, by: -1) {
                            if let end = normalized[previous].end {
                                previousEnd = end
                                break
                            }
                            if let start = normalized[previous].start {
                                previousEnd = start
                                break
                            }
                        }
                    }
                    var nextStart: TimeInterval?
                    if index + 1 < normalized.count {
                        for next in (index + 1)..<normalized.count {
                            if let start = normalized[next].start {
                                nextStart = start
                                break
                            }
                        }
                    }
                    let start: TimeInterval
                    if let previousEnd {
                        start = previousEnd
                    } else if let nextStart {
                        start = nextStart
                    } else {
                        start = state.start
                    }
                    var end: TimeInterval
                    if let nextStart {
                        end = max(start, nextStart)
                    } else if let previousEnd {
                        end = max(previousEnd + 0.2, state.end > state.start ? state.end : previousEnd + 0.3)
                    } else {
                        end = state.end > state.start ? state.end : start + 0.5
                    }
                    if end < start { end = start }
                    normalized[index].start = start
                    normalized[index].end = end
                }
                for item in normalized {
                    guard let start = item.start, let end = item.end, !item.text.isEmpty else { continue }
                    parts.append(
                        LyricPart(
                            time: max(0, start),
                            endTime: max(max(0, start), end),
                            text: item.text
                        )
                    )
                }
            }
            let endTime = state.end > state.start ? state.end : nil
            finishedLines.append(
                LyricLine(
                    time: max(0, state.start),
                    text: fullText,
                    endTime: endTime,
                    parts: parts,
                    isBackground: state.isBackground
                )
            )
        }
    }
}

// MARK: - Track cleanup

public enum TrackQuery {
    private static let bracketPattern = #"[\(\[][^\)\]]*[\)\]]"#
    private static let keywordPattern = #"(?i)\b(official|video|audio|lyrics?|hd|4k|mv|visualizer|remaster(?:ed)?)\b"#

    /// Removes release/video noise such as "(Official Video)" or "[HD]" from a title, and
    /// keeps only the song part of YouTube video-style titles ("Song | Movie | Artist | ...").
    public static func cleanTitle(_ title: String) -> String {
        let originalFull = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var original = originalFull
        if let barIndex = original.firstIndex(of: "|") {
            let head = original[..<barIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            if head.count >= 2 {
                original = String(head)
            }
        }
        guard let bracketRegex = try? NSRegularExpression(pattern: bracketPattern),
              let keywordRegex = try? NSRegularExpression(pattern: keywordPattern) else {
            return original
        }
        let ns = original as NSString
        let matches = bracketRegex.matches(in: original, range: NSRange(location: 0, length: ns.length))
        let mutable = NSMutableString(string: original)
        for match in matches.reversed() {
            let segment = ns.substring(with: match.range)
            let segmentNS = segment as NSString
            let keywordRange = NSRange(location: 0, length: segmentNS.length)
            if keywordRegex.firstMatch(in: segment, range: keywordRange) != nil {
                mutable.deleteCharacters(in: match.range)
            }
        }
        let cleaned = mutable
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? original : cleaned
    }
}

// MARK: - Manual lyrics search result

public struct LyricsSearchResult: Identifiable, Hashable, Sendable {
    public let id: Int
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let duration: TimeInterval?
    public let synced: Lyrics

    public init(
        id: Int,
        trackName: String,
        artistName: String,
        albumName: String?,
        duration: TimeInterval?,
        synced: Lyrics
    ) {
        self.id = id
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.duration = duration
        self.synced = synced
    }
}

// MARK: - lrc.red catalogue hit

public struct LRCredHit: Equatable, Sendable {
    public let isrc: String
    public let title: String
    public let artist: String
    public let album: String?
    public let duration: TimeInterval?

    public init(isrc: String, title: String, artist: String, album: String? = nil, duration: TimeInterval? = nil) {
        self.isrc = isrc
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

// MARK: - Lyrics client

public final class LyricsClient: Sendable {
    public static let userAgent = "PrismIpad/1.0 (https://github.com/adithya-s-119/prism-ipad)"
    public static let lrcRedUserAgent = "PrismIpad/1.0 (+https://github.com/adithya-s-119/prism-ipad)"

    private let session: URLSession
    private let baseURL: URL
    private let lrcRedBaseURL: URL
    private let rankedSources: RankedLyricsSources

    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://lrclib.net/api")!,
        lrcRedBaseURL: URL = URL(string: "https://lrc.red")!
    ) {
        self.session = session
        self.baseURL = baseURL
        self.lrcRedBaseURL = lrcRedBaseURL
        self.rankedSources = RankedLyricsSources(
            session: session,
            lrclibBaseURL: baseURL,
            lrcRedBaseURL: lrcRedBaseURL
        )
    }

    /// Finds lyrics for a track using the ranked provider chain ported from Stanza:
    /// Better Lyrics (syllable), Unison (syllable), BiniLyrics (syllable), Unison (word),
    /// Better Lyrics Portato (word), Musixmatch (word), lrc.red (word), Better Lyrics (line),
    /// Unison (line), BiniLyrics (line), LRCLib (line), Better Lyrics Legato (line),
    /// Musixmatch (line), lrc.red (line), Unison (plain), LRCLib (plain).
    public func lyrics(for track: Track) async throws -> Lyrics? {
        await rankedSources.lyrics(for: track)
    }

    /// Latin-letter romanization for each lyric line (nil for lines that are already Latin or
    /// could not be romanized). Used by the player's Romanize Lyrics toggle.
    public func romanize(texts: [String], title: String, artist: String, album: String? = nil) async -> [String?] {
        await LyricsRomanizer.romanize(
            texts: texts,
            title: title,
            artist: artist,
            album: album,
            session: session
        )
    }

    // MARK: - lrc.red (free, TTML word/syllable/line timing)

    private func fetchLRCred(title: String, artist: String, duration: Int?) async -> Lyrics? {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return nil }
        let cleanedArtist = Self.simplifiedArtist(artist)
        let query = [cleanedTitle, cleanedArtist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        var components = URLComponents(
            url: lrcRedBaseURL.appendingPathComponent("search.json"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let searchURL = components?.url else { return nil }
        guard let data = await fetchData(searchURL, accept: "application/json", timeout: 8) else {
            return nil
        }
        let hits = Self.parseLRCredHits(data)
        let track = Track(
            videoId: "",
            title: title,
            artist: artist,
            durationSeconds: duration
        )
        guard let hit = Self.pickLRCredHit(hits, track: track, cleanedTitle: title) else {
            return nil
        }
        let ttmlURL = lrcRedBaseURL
            .appendingPathComponent("s")
            .appendingPathComponent("\(hit.isrc).ttml")
        guard let ttmlData = await fetchData(
            ttmlURL,
            accept: "application/xml, text/plain, */*",
            timeout: 8
        ), let xml = String(data: ttmlData, encoding: .utf8) else {
            return nil
        }
        let lyrics = TTMLParser.parse(xml, source: "lrc.red")
        return lyrics.isSynced ? lyrics : nil
    }

    static func simplifiedArtist(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - Topic", " - VEVO", "VEVO"] where value.hasSuffix(suffix) {
            value = String(value.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    static func parseLRCredHits(_ data: Data) -> [LRCredHit] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hits = root["hits"] as? [[String: Any]] else {
            return []
        }
        return hits.compactMap { entry in
            guard let isrc = entry["isrc"] as? String,
                  !isrc.isEmpty,
                  isrc.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  let title = entry["title"] as? String, !title.isEmpty,
                  let artist = entry["artist"] as? String, !artist.isEmpty else {
                return nil
            }
            let duration: TimeInterval?
            if let number = entry["duration"] as? Double {
                duration = number
            } else if let number = entry["duration"] as? Int {
                duration = Double(number)
            } else if let text = entry["duration"] as? String {
                duration = Double(text)
            } else {
                duration = nil
            }
            return LRCredHit(
                isrc: isrc,
                title: title,
                artist: artist,
                album: entry["album"] as? String,
                duration: duration
            )
        }
    }

    static func fold(_ value: String) -> String {
        let lower = value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
        var output = ""
        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                output += String(scalar)
            } else {
                output.append(" ")
            }
        }
        return output.split(separator: " ").joined(separator: " ")
    }

    static func foldTitle(_ value: String) -> String {
        var text = value
        if let regex = try? NSRegularExpression(pattern: #"\s*[\(\[][^\)\]]*[\)\]]"#) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(location: 0, length: (text as NSString).length),
                withTemplate: ""
            )
        }
        return fold(text)
    }

    static func pickLRCredHit(
        _ hits: [LRCredHit],
        track: Track,
        cleanedTitle: String? = nil
    ) -> LRCredHit? {
        guard !hits.isEmpty else { return nil }
        let expectedTitle = foldTitle(cleanedTitle ?? TrackQuery.cleanTitle(track.title))
        guard !expectedTitle.isEmpty else { return nil }
        let expectedArtist = fold(track.artist)
        let artistTokens = Set(expectedArtist.split(separator: " ").map(String.init))
        let expectedDuration = track.durationSeconds.map(Double.init)

        func titleMatch(_ hit: LRCredHit) -> (ok: Bool, exact: Bool) {
            let candidate = foldTitle(hit.title)
            guard !candidate.isEmpty else { return (false, false) }
            if candidate == expectedTitle { return (true, true) }
            let shorter = min(candidate.count, expectedTitle.count)
            if shorter >= 4, candidate.contains(expectedTitle) || expectedTitle.contains(candidate) {
                return (true, false)
            }
            return (false, false)
        }

        func artistMatch(_ hit: LRCredHit) -> Bool {
            guard !expectedArtist.isEmpty else { return true }
            let candidate = fold(hit.artist)
            guard !candidate.isEmpty else { return false }
            if candidate == expectedArtist || candidate.contains(expectedArtist) || expectedArtist.contains(candidate) {
                return true
            }
            let tokens = Set(candidate.split(separator: " ").map(String.init))
            return !tokens.isDisjoint(with: artistTokens)
        }

        func durationDiff(_ hit: LRCredHit) -> Double? {
            guard let expectedDuration, let hitDuration = hit.duration else { return nil }
            return abs(expectedDuration - hitDuration)
        }

        var strict: [(hit: LRCredHit, diff: Double, exact: Bool)] = []
        var relaxed: [(hit: LRCredHit, diff: Double)] = []
        for hit in hits {
            let titleResult = titleMatch(hit)
            guard titleResult.ok else { continue }
            if let diff = durationDiff(hit), diff > 20 { continue }
            let diff = durationDiff(hit) ?? 0
            if artistMatch(hit) {
                strict.append((hit, diff, titleResult.exact))
            } else if titleResult.exact, diff <= 8 {
                relaxed.append((hit, diff))
            }
        }
        if let best = strict.min(by: { lhs, rhs in
            if lhs.exact != rhs.exact { return lhs.exact && !rhs.exact }
            return lhs.diff < rhs.diff
        }) {
            return best.hit
        }
        return relaxed.min { $0.diff < $1.diff }?.hit
    }

    // MARK: - LRCLIB fallback

    private func fetchLRCLIB(track: Track, title: String) async -> Lyrics? {
        if let album = track.album, !album.isEmpty, let duration = track.durationSeconds {
            let getItems = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: track.artist),
                URLQueryItem(name: "album_name", value: album),
                URLQueryItem(name: "duration", value: String(duration))
            ]
            if let data = try? await fetch(makeURL(path: "get", queryItems: getItems)),
               let lyrics = Self.parseGetResponse(data) {
                return Self.tagged(lyrics, source: "LRCLIB")
            }
        }

        if let queryURL = makeURL(path: "search", queryItems: [URLQueryItem(name: "q", value: title)]),
           let data = try? await fetch(queryURL) {
            let candidates = Self.parseSearchResults(data)
            if let best = Self.pickBest(from: candidates, track: track, cleanedTitle: title) {
                return Self.tagged(best.synced, source: "LRCLIB")
            }
        }

        let structured = (try? await search(query: title, artist: track.artist)) ?? []
        if let best = Self.pickBest(from: structured, track: track, cleanedTitle: title) {
            return Self.tagged(best.synced, source: "LRCLIB")
        }
        return nil
    }

    private static func tagged(_ lyrics: Lyrics, source: String) -> Lyrics {
        Lyrics(synced: lyrics.synced, plain: lyrics.plain, source: lyrics.source ?? source)
    }

    public func search(query: String, artist: String?) async throws -> [LyricsSearchResult] {
        var items = [URLQueryItem(name: "track_name", value: query)]
        if let artist, !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        if let data = try await fetch(makeURL(path: "search", queryItems: items)) {
            let results = Self.parseSearchResults(data)
            if !results.isEmpty {
                return results
            }
        }
        if let data = try await fetch(makeURL(path: "search", queryItems: [URLQueryItem(name: "q", value: query)])) {
            return Self.parseSearchResults(data)
        }
        return []
    }

    // MARK: - Candidate selection

    static func pickBest(
        from candidates: [LyricsSearchResult],
        track: Track,
        cleanedTitle: String? = nil
    ) -> LyricsSearchResult? {
        guard !candidates.isEmpty else { return nil }
        let expectedTitle = (cleanedTitle ?? TrackQuery.cleanTitle(track.title)).lowercased()
        let synced = candidates.filter { $0.synced.isSynced }

        func normalizedTitle(_ raw: String) -> String {
            raw.lowercased()
                .replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func titleMatches(_ candidate: LyricsSearchResult) -> Bool {
            let name = normalizedTitle(candidate.trackName)
            guard !name.isEmpty, !expectedTitle.isEmpty else { return false }
            if name == expectedTitle { return true }
            guard name.count >= 3, expectedTitle.count >= 3 else { return false }
            return expectedTitle.hasPrefix(name) || name.hasPrefix(expectedTitle)
        }

        if let target = track.durationSeconds {
            let nearby = synced.filter { candidate in
                guard let duration = candidate.duration else { return false }
                return abs(duration - Double(target)) <= 5.0
            }
            if let best = nearby.min(by: { lhs, rhs in
                let lm = titleMatches(lhs) ? 0 : 1
                let rm = titleMatches(rhs) ? 0 : 1
                if lm != rm { return lm < rm }
                return abs((lhs.duration ?? 0) - Double(target)) < abs((rhs.duration ?? 0) - Double(target))
            }) {
                return best
            }
        }
        if let exactSynced = synced.first(where: titleMatches) {
            return exactSynced
        }
        if let firstSynced = synced.first {
            return firstSynced
        }
        if let exactPlain = candidates.first(where: { titleMatches($0) && $0.synced.plain != nil }) {
            return exactPlain
        }
        return candidates.first(where: { $0.synced.plain != nil })
    }

    // MARK: - Pure parsing helpers

    static func parseGetResponse(_ data: Data) -> Lyrics? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return lyricsFromPlainAndSynced(
            syncedLyrics: object["syncedLyrics"] as? String,
            plainLyrics: object["plainLyrics"] as? String
        )
    }

    static func lyricsFromPlainAndSynced(syncedLyrics: String?, plainLyrics: String?) -> Lyrics? {
        let parsedSynced = LRCParser.parse(syncedLyrics ?? "")
        let plainTrimmed = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = (plainTrimmed?.isEmpty == false) ? plainLyrics : nil
        if !parsedSynced.synced.isEmpty {
            return Lyrics(synced: parsedSynced.synced, plain: plain)
        }
        if let plain = plain {
            return Lyrics(synced: [], plain: plain)
        }
        return nil
    }

    public static func parseSearchResults(_ data: Data) -> [LyricsSearchResult] {
        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        return array.compactMap { entry in
            guard let id = intValue(entry["id"]),
                  let trackName = entry["trackName"] as? String,
                  let artistName = entry["artistName"] as? String else {
                return nil
            }
            let entryLyrics = lyricsFromPlainAndSynced(
                syncedLyrics: entry["syncedLyrics"] as? String,
                plainLyrics: entry["plainLyrics"] as? String
            ) ?? Lyrics()
            let duration: TimeInterval?
            if let number = entry["duration"] as? Double {
                duration = number
            } else if let number = entry["duration"] as? Int {
                duration = Double(number)
            } else {
                duration = nil
            }
            return LyricsSearchResult(
                id: id,
                trackName: trackName,
                artistName: artistName,
                albumName: entry["albumName"] as? String,
                duration: duration,
                synced: entryLyrics
            )
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let string = value as? String { return Int(string) }
        if let number = value as? Double { return Int(number) }
        return nil
    }

    // MARK: - Networking

    private func makeURL(path: String, queryItems: [URLQueryItem]) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        return components?.url
    }

    private func fetchData(_ url: URL, accept: String, timeout: TimeInterval) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.httpMethod = "GET"
        request.setValue(Self.lrcRedUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    /// Returns nil for 404 (no lyrics), throws for other non-2xx responses.
    private func fetch(_ url: URL?) async throws -> Data? {
        guard let url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        // 404 (and other 4xx like 400 for incomplete /get parameters) mean "no lyrics".
        if (400..<500).contains(http.statusCode) { return nil }
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
