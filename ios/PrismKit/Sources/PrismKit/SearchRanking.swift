import Foundation

/// Client-side ranking for YouTube Music search results, modelled on Prism's search
/// optimisation: exact title matches first, songs preferred over music videos, covers,
/// remixes and other knock-offs demoted unless the query asks for them, and abbreviations
/// ("adtr", "rhcp") understood. Ties lean toward the more-played result.
public enum SearchRanker {
    // MARK: Normalisation

    /// Lowercase, no accents or punctuation, "&" as "and", single spaces.
    public static func normalize(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        var out = ""
        var pendingSpace = false
        for character in folded {
            if character == " " || character == "\t" || character == "\n" {
                pendingSpace = true
                continue
            }
            if character == "&" {
                if !out.isEmpty { out.append(" ") }
                out.append("and")
                pendingSpace = true
                continue
            }
            if character.isLetter || character.isNumber {
                if pendingSpace && !out.isEmpty { out.append(" ") }
                pendingSpace = false
                out.append(character)
            }
            // Punctuation and other marks are dropped without leaving a gap ("AC/DC" -> "acdc").
        }
        return out
    }

    /// Title without bracketed suffixes or " - …" tails ("1989 (Taylor's Version)" -> "1989").
    public static func core(_ title: String) -> String {
        var result = title
        result = result.replacingOccurrences(
            of: #"\s*[\(\[].*?[\)\]]"#,
            with: "",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"\s+-\s+.*$"#,
            with: "",
            options: .regularExpression
        )
        return normalize(result)
    }

    /// "A Day To Remember" -> "adtr"; nil for single-word names.
    public static func initials(of name: String) -> String? {
        let words = core(name).split(separator: " ").map(String.init)
        guard words.count >= 2 else { return nil }
        return words.map { String($0.prefix(1)) }.joined()
    }

    // MARK: Knock-off detection

    private static let knockoffWords = [
        "instrumental", "karaoke", "cover", "tribute", "sped up", "slowed", "nightcore",
        "8d", "lofi", "lo fi", "piano version", "made famous", "flip", "remix", "mashup", "bootleg"
    ]

    private static func tailText(_ title: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"[\(\[][^\)\]]*[\)\]]|\s-\s.*$"#) else {
            return ""
        }
        let ns = title as NSString
        let matches = regex.matches(in: title, range: NSRange(location: 0, length: ns.length))
        return matches.map { ns.substring(with: $0.range) }.joined(separator: " ")
    }

    /// Knock-off words found in the title's brackets or " - …" tail that the query didn't ask for.
    public static func knockoffMarks(title: String, query: String) -> [String] {
        let normalizedQuery = normalize(query)
        let asked = Set(normalizedQuery.split(separator: " ").map(String.init))
        let tails = normalize(tailText(title))
        guard !tails.isEmpty else { return [] }
        return knockoffWords.filter { mark in
            guard tails.contains(mark) else { return false }
            let words = mark.split(separator: " ").map(String.init)
            return words.contains { !asked.contains($0) }
        }
    }

    // MARK: Match quality

    /// 0...1: how well `title` (plus `extra`, e.g. the artist) matches the query.
    public static func match(query: String, title: String, extra: String = "") -> Double {
        let q = normalize(query)
        guard !q.isEmpty else { return 0 }
        let t = normalize(title)
        if t == q { return 1.0 }
        if core(title) == q {
            return knockoffMarks(title: title, query: query).isEmpty ? 0.97 : 0.7
        }
        let qWords = q.split(separator: " ").map(String.init)
        let allWords = Set(normalize(title + " " + extra).split(separator: " ").map(String.init))
        let coreWords = core(title).split(separator: " ").map(String.init)
        // Title and artist typed together ("do i wanna know arctic monkeys").
        if !coreWords.isEmpty,
           qWords.allSatisfy({ allWords.contains($0) }),
           coreWords.allSatisfy({ qWords.contains($0) }) {
            return 0.95
        }
        if initials(of: title) == q { return 0.9 }
        if t.hasPrefix(q) { return 0.75 }
        if qWords.allSatisfy({ word in allWords.contains { $0.hasPrefix(word) } }) { return 0.6 }
        if !extra.isEmpty {
            let names = extra
                .components(separatedBy: CharacterSet(charactersIn: ",&"))
                .flatMap { $0.components(separatedBy: " • ") }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if names.contains(where: { initials(of: $0) == q }) { return 0.55 }
        }
        if t.contains(q) { return 0.45 }
        return 0.2
    }

    // MARK: Popularity

    /// Parses a view/play/listener count token such as "3.3M views" or "1.8B plays".
    public static func popularity(in tokens: [String]) -> Int {
        for token in tokens {
            let lower = token.lowercased()
            let isStat = lower.contains("view") || lower.contains("play")
                || lower.contains("listener") || lower.contains("subscriber")
            if isStat, let value = parseCount(token) {
                return value
            }
        }
        return 0
    }

    static func parseCount(_ text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d[\d.,]*)\s*([kmb])?"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let numberText = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
        guard let number = Double(numberText) else { return nil }
        var multiplier = 1.0
        if match.range(at: 2).location != NSNotFound {
            switch ns.substring(with: match.range(at: 2)).lowercased() {
            case "k": multiplier = 1_000
            case "m": multiplier = 1_000_000
            case "b": multiplier = 1_000_000_000
            default: multiplier = 1
            }
        }
        return Int(number * multiplier)
    }

    // MARK: Scores

    /// Score for a song result. Higher is better.
    public static func songScore(
        query: String,
        title: String,
        artist: String,
        isVideo: Bool,
        popularity: Int,
        position: Int
    ) -> Double {
        let quality = match(query: query, title: title, extra: artist)
        // A song wins over its music video when both answer the query equally well.
        let weight = isVideo ? 0.72 : 0.86
        // Covers, remixes, slowed edits and other knock-offs sit below the real song unless asked for.
        let adjusted = knockoffMarks(title: title, query: query).isEmpty ? quality : quality * 0.55
        var score = adjusted * weight - Double(position) * 0.015
        if adjusted >= 0.6, popularity > 0 {
            score += min(log10(Double(popularity) + 1) * 0.01, 0.09)
        }
        return score
    }

    /// Score for albums, artists and playlists.
    public static func itemScore(
        query: String,
        title: String,
        extra: String = "",
        weight: Double,
        position: Int
    ) -> Double {
        match(query: query, title: title, extra: extra) * weight - Double(position) * 0.02
    }
}
