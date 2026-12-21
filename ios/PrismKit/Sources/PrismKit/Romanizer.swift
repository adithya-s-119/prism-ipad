import Foundation

/// Romanizes lyric lines in non-Latin scripts into Latin letters (English alphabet).
/// Uses Google Translate's romanization when reachable (the same endpoint Prism's Romanizer
/// calls) and falls back to on-device ICU transliteration when offline or refused.
public enum LyricsRomanizer {
    /// True when `text` has letters outside the Latin script (Hindi, Japanese, Korean,
    /// Chinese, Arabic, Cyrillic, Greek, Thai, ...). Accented Latin text returns false.
    public static func needsRomanization(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            let value = scalar.value
            let isLatin = (0x0041...0x005A).contains(value)
                || (0x0061...0x007A).contains(value)
                || (0x00C0...0x024F).contains(value)
                || (0x1E00...0x1EFF).contains(value)
                || (0x2C60...0x2C7F).contains(value)
                || (0xA720...0xA7FF).contains(value)
            if !isLatin { return true }
        }
        return false
    }

    static func hasKana(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let value = scalar.value
            if (0x3040...0x30FF).contains(value)
                || (0x31F0...0x31FF).contains(value)
                || (0xFF66...0xFF9D).contains(value) {
                return true
            }
        }
        return false
    }

    /// A song with kana anywhere (lyrics, title, artist or album) is read as Japanese, so a
    /// line of only kanji is romanized the Japanese way rather than as Chinese pinyin.
    public static func shouldUseJapanese(
        title: String,
        artist: String,
        album: String? = nil,
        texts: [String]
    ) -> Bool {
        if hasKana(title) || hasKana(artist) || hasKana(album ?? "") { return true }
        return texts.contains(where: hasKana)
    }

    public static func romanize(
        texts: [String],
        title: String,
        artist: String,
        album: String? = nil,
        session: URLSession = .shared
    ) async -> [String?] {
        let japanese = shouldUseJapanese(title: title, artist: artist, album: album, texts: texts)
        return await romanize(texts: texts, japanese: japanese, session: session)
    }

    public static func romanize(
        texts: [String],
        japanese: Bool,
        session: URLSession = .shared
    ) async -> [String?] {
        var results = [String?](repeating: nil, count: texts.count)
        let indexes = texts.indices.filter { needsRomanization(texts[$0]) }
        guard !indexes.isEmpty else { return results }
        let wanted = indexes.map { texts[$0] }
        let language = japanese ? "ja" : "auto"

        var batched: [String]?
        if wanted.count == 1 {
            if let value = await request(wanted[0], language: language, session: session) {
                batched = [value]
            }
        } else {
            let barJoined = wanted.joined(separator: "\n|\n")
            if let value = await request(barJoined, language: language, session: session) {
                let parts = value.components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if parts.count == wanted.count { batched = parts }
            }
            if batched == nil {
                let lineJoined = wanted.joined(separator: "\n")
                if let value = await request(lineJoined, language: language, session: session) {
                    let parts = value.components(separatedBy: "\n")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    if parts.count == wanted.count { batched = parts }
                }
            }
        }

        if let batched {
            for (offset, index) in indexes.enumerated() {
                let value = batched[offset]
                results[index] = value.isEmpty ? nil : value
            }
        } else {
            for index in indexes {
                let value = await request(texts[index], language: language, session: session)
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                results[index] = trimmed.isEmpty ? nil : trimmed
            }
        }

        // Offline or refused: transliterate on-device so the toggle still helps.
        for index in indexes where results[index] == nil {
            results[index] = localRomanization(texts[index])
        }
        return results
    }

    private static func request(_ text: String, language: String, session: URLSession) async -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let url = URL(
            string: "https://translate.googleapis.com/translate_a/single?client=gtx&sl=\(language)&tl=en&dt=t&dt=rm"
        ) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("PrismIpad/1.0", forHTTPHeaderField: "User-Agent")
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "q", value: text)]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            return nil
        }
        var roman = ""
        for segment in segments {
            guard let fields = segment as? [Any], fields.count > 3 else { continue }
            // Google puts the romanization in its own entry, whose first field (translation) is null.
            if !(fields[0] is String), let chunk = fields[3] as? String {
                roman += chunk
            }
        }
        let cleaned = collapseWhitespace(roman)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func localRomanization(_ text: String) -> String? {
        let transform = StringTransform(rawValue: "Any-Latin; Latin-ASCII")
        let latin = text.applyingTransform(transform, reverse: false) ?? ""
        let cleaned = collapseWhitespace(latin)
        guard !cleaned.isEmpty, cleaned != text else { return nil }
        return cleaned
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
