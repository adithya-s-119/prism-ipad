import Foundation

/// Picks a song's official music video from YouTube Music's VIDEOS search results, following
/// Prism's MusicVideoMatch rules: posted by the artist (or their label), the same song title,
/// the right length, and never a lyric video, karaoke, cover, reaction or fan upload.
public enum MusicVideoMatcher {
    public static func pick(song: Track, videos: [Track]) -> String? {
        let title = norm(song.title)
        var artistSet = Set(splitArtists(song.artist).map(norm).filter { !$0.isEmpty })
        let combinedArtist = norm(song.artist)
        if !combinedArtist.isEmpty { artistSet.insert(combinedArtist) }
        let artists = Array(artistSet)
        guard !title.isEmpty, !artists.isEmpty else { return nil }
        let songWords = song.title.lowercased()
        let source = sourceWords(in: song.title)

        func has(_ words: [NSRegularExpression], _ text: String) -> Bool {
            words.contains { regex in
                matches(regex, text) && !matches(regex, songWords)
            }
        }

        let candidates = videos.filter { video in
            sameTitle(song: song, video: video)
                && !has(neverWords, video.title.lowercased())
                && (ownChannel(video: video, artists: artists) || !has(neverWords, video.artist.lowercased()))
        }

        if let picked = candidates.first(where: { video in
            let byArtist = ownChannel(video: video, artists: artists) || byLabel(video: video, artists: artists)
            return byArtist
                && lengthWithin(song: song, video: video, seconds: looseSeconds)
                && !has(otherTakeWords, video.title.lowercased())
        }) {
            return picked.videoId
        }

        // A studio song takes nobody else's upload: re-uploads and fan lyric videos look like the song.
        if source.isEmpty { return nil }

        return candidates.first(where: { video in
            let words = video.title.lowercased()
            let whereText = words + " " + video.artist.lowercased()
            let namesArtist = artists.contains { norm(words).contains($0) }
            let songDuration = song.durationSeconds ?? 0
            let videoDuration = video.durationSeconds ?? 0
            return lengthWithin(song: song, video: video, seconds: tightSeconds)
                && songDuration > 0 && videoDuration > 0
                && namesArtist
                && source.contains { whereText.contains($0) }
        })?.videoId
    }

    // MARK: - Helpers

    private static let looseSeconds = 150
    private static let tightSeconds = 4

    private static func splitArtists(_ raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: ",&•"))
            .flatMap { $0.components(separatedBy: " feat. ") }
            .flatMap { $0.components(separatedBy: " ft. ") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func lengthWithin(song: Track, video: Track, seconds: Int) -> Bool {
        let songDuration = song.durationSeconds ?? 0
        let videoDuration = video.durationSeconds ?? 0
        if songDuration == 0 || videoDuration == 0 { return true }
        return abs(songDuration - videoDuration) <= seconds
    }

    static func norm(_ raw: String) -> String {
        let stripped = replacing(bracketRegex, in: raw.lowercased(), with: "")
        var out = ""
        out.reserveCapacity(stripped.count)
        for character in stripped where character.isLetter || character.isNumber {
            out.append(character)
        }
        return out
    }

    /// "NirvanaVEVO", "Queen Music videos", "Artist - Topic" -> "nirvana", "queen", "artist".
    static func officialChannel(_ raw: String) -> String {
        let original = norm(raw)
        var value = original
        let suffixes = [
            "officialartistchannel", "musicvideos", "official", "oficial", "officiel", "offiziell",
            "ufficiale", "videos", "video", "music", "vevo", "topic", "channel", "tv"
        ]
        var changed = true
        while changed {
            changed = false
            for suffix in suffixes where value.count > suffix.count && value.hasSuffix(suffix) {
                value.removeLast(suffix.count)
                changed = true
                break
            }
        }
        if value.hasPrefix("official"), value.count > "official".count {
            value.removeFirst("official".count)
        }
        return value.isEmpty ? original : value
    }

    private static func ownChannel(video: Track, artists: [String]) -> Bool {
        let channel = officialChannel(video.artist)
        guard !channel.isEmpty else { return false }
        return artists.contains(channel)
    }

    private static func byLabel(video: Track, artists: [String]) -> Bool {
        let title = norm(video.title)
        guard artists.contains(where: { title.contains($0) }) else { return false }
        let channel = video.artist.lowercased()
        let normalizedChannel = norm(video.artist)
        if knownLabels.contains(normalizedChannel) { return true }
        return matches(labelWordRegex, channel) && matches(officialOnlyRegex, video.title.lowercased())
    }

    private static func sameTitle(song: Track, video: Track) -> Bool {
        let want = core(title: song.title, names: [])
        if want.isEmpty { return false }
        var names = [String]()
        for raw in [song.artist, video.artist] {
            for part in splitArtists(raw) {
                let normalized = norm(part)
                if normalized.count >= 2 {
                    names.append(normalized)
                    let channel = officialChannel(normalized)
                    if channel.count >= 2 { names.append(channel) }
                }
            }
        }
        names = Array(Set(names)).sorted { $0.count > $1.count }
        return core(title: video.title, names: names) == want
    }

    private static func core(title: String, names: [String]) -> String {
        var text = title.lowercased()
        text = replacing(bracketRegex, in: text, with: " ")
        if let range = text.range(of: " | ") { text = String(text[..<range.lowerBound]) }
        if let range = text.range(of: " // ") { text = String(text[..<range.lowerBound]) }
        text = replacing(featRegex, in: text, with: " ")
        text = replacing(officialWordRegex, in: text, with: " ")
        text = norm(text)
        for name in names where !name.isEmpty && text != name {
            text = text.replacingOccurrences(of: name, with: "")
        }
        return text
    }

    private static func sourceWords(in title: String) -> Set<String> {
        let lowered = title.lowercased()
        let ns = lowered as NSString
        let matches = bracketRegex.matches(in: lowered, range: NSRange(location: 0, length: ns.length))
        var result = Set<String>()
        for match in matches {
            let range = match.range
            guard range.location != NSNotFound, range.length >= 2 else { continue }
            let content = ns.substring(with: range)
            let inner = String(content.dropFirst().dropLast())
            for token in inner.components(separatedBy: CharacterSet.alphanumerics.inverted) {
                if token.count > 2 && !genericWords.contains(token) {
                    result.insert(token)
                }
            }
        }
        return result
    }

    // MARK: - Regexes

    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are fixed literals defined in this file.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: NSRange(text.startIndex..., in: text),
            withTemplate: template
        )
    }

    private static let bracketRegex = regex(#"\(.*?\)|\[.*?\]"#)
    private static let featRegex = regex(#"\s(ft\.?|feat\.?|featuring)\s.*$"#)
    private static let officialWordRegex = regex(#"(?<![\p{L}])(official|music|video|videoclip|clip|hd|4k|hq|remastered|remaster|visualizer|mv|m/v)(?![\p{L}])"#)
    private static let officialOnlyRegex = regex(#"(?<![\p{L}])official(?![\p{L}])"#)
    private static let labelWordRegex = regex(#"(?<![\p{L}])(records|recordings|music group|entertainment|label)(?![\p{L}])"#)

    private static func words(_ list: [String]) -> [NSRegularExpression] {
        list.map { word in
            let escaped = NSRegularExpression.escapedPattern(for: word)
            return regex(#"(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#)
        }
    }

    private static let neverWords: [NSRegularExpression] = words([
        "lyric", "lyrics", "letra", "letras", "paroles", "testo", "traducida", "traducción",
        "sub español", "subtitulad", "karaoke", "instrumental", "reaction", "tutorial", "lesson",
        "guitar", "piano", "drum", "bass", "slowed", "sped up", "nightcore", "8d", "fan made",
        "fanmade", "remix", "highlights", "edit audio", "official audio", "audio oficial",
        "audio only", "rebassed", "bass boosted", "bassboosted", "boosted", "reverb", "daycore",
        "speed up", "1 hour", "10 hours", "loop", "mashup", "parody", "ai cover"
    ]) + [
        regex(#"(?<![\p{L}])\d+\s?hz(?![\p{L}])"#)
    ]

    private static let otherTakeWords: [NSRegularExpression] = words([
        "cover", "acoustic", "acústic", "unplugged", "live", "en vivo", "ao vivo", "concert", "session"
    ])

    private static let genericWords: Set<String> = [
        "feat", "with", "from", "the", "and", "version", "session", "sessions", "live", "remaster",
        "remastered", "edit", "radio", "mix", "original", "deluxe", "explicit", "clean", "cover",
        "acoustic", "mono", "stereo", "single"
    ]

    private static let knownLabels: Set<String> = [
        "fueledbyramen", "atlanticrecords", "warnerrecords", "warnermusic", "elektrarecords",
        "roadrunnerrecords", "interscope", "interscoperecords", "republicrecords", "islandrecords",
        "defjam", "defjamrecordings", "capitolrecords", "columbiarecords", "epicrecords",
        "rcarecords", "sonymusic", "sonymusicentertainment", "universalmusicgroup", "emimusic",
        "parlophone", "parlophonerecords", "epitaphrecords", "hopelessrecords", "riserecords",
        "sumerianrecords", "nuclearblastrecords", "spinninrecords", "monstercat", "ultramusic",
        "armadamusic", "xlrecordings", "subpop", "dominorecordco", "4ad", "matadorrecords",
        "bigmachinerecords", "rhinorecords", "motownrecords", "topdawgent", "xorecords",
        "glassnoterecords"
    ]
}
