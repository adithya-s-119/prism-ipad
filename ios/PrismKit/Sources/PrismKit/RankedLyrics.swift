import Foundation

/// Synchronization quality tiers used by the ranked lyric provider chain. Lower is better.
enum LyricsSyncQuality: Int, Comparable, Sendable {
    case syllable = 0
    case word = 1
    case line = 2
    case plain = 3

    static func < (lhs: LyricsSyncQuality, rhs: LyricsSyncQuality) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum LyricsSource: String, Sendable, Hashable {
    case betterLyrics = "better_lyrics"
    case unison
    case binilyrics
    case portato
    case musixmatch
    case lrcRed = "lrc_red"
    case lrclib
    case legato
}

struct RankedLyricsResult: Sendable {
    let lyrics: Lyrics
    let quality: LyricsSyncQuality
}

struct TimedWord: Equatable, Sendable {
    let text: String
    let start: TimeInterval
    let end: TimeInterval
    let glue: Bool
}

struct TimedLineData: Equatable, Sendable {
    let start: TimeInterval
    let end: TimeInterval
    let words: [TimedWord]
}

struct LyricsQuery: Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: Double
}

/// Ranked lyric providers ported from Stanza (`D:\projects\opencode\lyrics view`):
///
///   Better Lyrics (syllable), Unison (syllable), BiniLyrics (syllable),
///   Unison (word), Better Lyrics Portato (word), Musixmatch (word),
///   lrc.red (word), Better Lyrics (line), Unison (line), BiniLyrics (line),
///   LRCLib (line), Better Lyrics Legato (line), Musixmatch (line),
///   lrc.red (line), Unison (plain), LRCLib (plain).
///
/// A provider is queried at most once per lookup. If it answers with a better sync level
/// than the current row asks for, that answer is kept and accepted at the earlier row.
actor RankedLyricsSources {
    static let sourceOrder: [(source: LyricsSource, quality: LyricsSyncQuality)] = [
        (.betterLyrics, .syllable),
        (.unison, .syllable),
        (.binilyrics, .syllable),
        (.unison, .word),
        (.portato, .word),
        (.musixmatch, .word),
        (.lrcRed, .word),
        (.betterLyrics, .line),
        (.unison, .line),
        (.binilyrics, .line),
        (.lrclib, .line),
        (.legato, .line),
        (.musixmatch, .line),
        (.lrcRed, .line),
        (.unison, .plain),
        (.lrclib, .plain)
    ]

    static let displayNames: [LyricsSource: String] = [
        .betterLyrics: "Better Lyrics",
        .unison: "Unison",
        .binilyrics: "BiniLyrics",
        .portato: "Better Lyrics Portato",
        .musixmatch: "Musixmatch",
        .lrcRed: "lrc.red",
        .lrclib: "LRCLib",
        .legato: "Better Lyrics Legato"
    ]

    private static let betterLyricsEndpoint = "https://lyrics-api.boidu.dev/getLyrics"
    private static let portatoEndpoint = "https://lyrics-api.boidu.dev/qq/getLyrics"
    private static let legatoEndpoint = "https://lyrics-api.boidu.dev/kugou/getLyrics"
    private static let unisonEndpoints = [
        "https://unison.betterlyrics.org/lyrics",
        "https://unison.boidu.dev/lyrics"
    ]
    private static let binilyricsEndpoint = "https://lyrics-api.binimum.org/"
    private static let musixmatchEndpoint = "https://apic.musixmatch.com/ws/1.1"
    private static let musixmatchAppID = "android-player-v1.0"
    private static let musixmatchUserAgent = "Dalvik/2.1.0 (Linux; U; Android 10)"
    private static let userAgent = "PrismIpad/1.0 (+https://github.com/adithya-s-119/prism-ipad)"
    private static let requestTimeout: TimeInterval = 8
    private static let musixmatchTokenTTL: TimeInterval = 10 * 24 * 3600

    private static let titleNoisePattern = #"\s*[\(\[]\s*(official\s*(music\s*)?video|official\s*audio|official\s*lyric\s*video|lyrics?|lyric\s*video|visuali[sz]er|music\s*video|audio|video|hd|hq|4k|8k|explicit|clean|(\d{4}\s*)?remaster(ed)?(\s*\d{4})?|live(\s*(at|from|in)\s*[^\)\]]*)?|radio\s*edit|feat\.?\s*[^\)\]]*|ft\.?\s*[^\)\]]*|featuring\s*[^\)\]]*)\s*[\)\]]"#
    private static let creditPattern = #"^\s*(lyrics?|compos(?:ed|er)|produc(?:ed|er)|written|arrang(?:ed|er)|mix(?:ed|er)|master(?:ed|ing)|engineer(?:ed)?|vocals?|guitars?|bass|drums?|keyboards?|programm(?:ed|ing)|record(?:ed|ing)|string[s]?|piano|synthesizers?)\s*(?:by|:)"#
    private static let creditPatternCJK = #"^\s*(作词|作詞|作曲|编曲|編曲|制作人|製作人|监制|監製|混音|录音|錄音|母带|母帶|和声|和聲|吉他|贝斯|貝斯|鼓|键盘|鍵盤|弦乐|弦樂|작사|작곡|편곡)\s*[:：]"#

    private let session: URLSession
    private let lrclibBaseURL: URL
    private let lrcRedBaseURL: URL
    private var musixmatchToken: String?
    private var musixmatchTokenAt: Date?

    init(session: URLSession, lrclibBaseURL: URL, lrcRedBaseURL: URL) {
        self.session = session
        self.lrclibBaseURL = lrclibBaseURL
        self.lrcRedBaseURL = lrcRedBaseURL
    }

    // MARK: - Ranked chain

    func lyrics(for track: Track) async -> Lyrics? {
        let (artist, title) = Self.guessArtistTitle(title: track.title, artist: track.artist)
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return nil }
        let query = LyricsQuery(
            title: cleanedTitle,
            artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
            album: (track.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            duration: Double(track.durationSeconds ?? 0)
        )
        var attempted = Set<LyricsSource>()
        var fetched: [LyricsSource: RankedLyricsResult] = [:]
        for row in Self.sourceOrder {
            if !attempted.contains(row.source) {
                attempted.insert(row.source)
                if let result = await fetch(source: row.source, query: query) {
                    fetched[row.source] = result
                }
            }
            guard let result = fetched[row.source] else { continue }
            if result.quality <= row.quality {
                return result.lyrics
            }
        }
        return nil
    }

    /// Pure selection rule used by `lyrics(for:)` and tests: the first provider row whose
    /// requested quality is at least as good as the result's actual quality wins.
    static func firstAcceptable(fetched: [LyricsSource: RankedLyricsResult]) -> Lyrics? {
        for row in sourceOrder {
            guard let result = fetched[row.source] else { continue }
            if result.quality <= row.quality {
                return result.lyrics
            }
        }
        return nil
    }

    private func fetch(source: LyricsSource, query: LyricsQuery) async -> RankedLyricsResult? {
        switch source {
        case .betterLyrics:
            return await fetchBetterLyrics(query)
        case .unison:
            return await fetchUnison(query)
        case .binilyrics:
            return await fetchBiniLyrics(query)
        case .portato:
            return await fetchPortato(query)
        case .musixmatch:
            return await fetchMusixmatch(query)
        case .lrcRed:
            return await fetchLrcRed(query)
        case .lrclib:
            return await fetchLrclib(query)
        case .legato:
            return await fetchLegato(query)
        }
    }

    private func displayName(_ source: LyricsSource) -> String {
        Self.displayNames[source] ?? source.rawValue
    }

    // MARK: - Better Lyrics

    private func fetchBetterLyrics(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let headers = betterLyricsHeaders()
        var seen = Set<String>()
        for params in betterLyricsTiers(query) {
            guard let url = Self.buildURL(Self.betterLyricsEndpoint, params: params),
                  seen.insert(url.absoluteString).inserted else { continue }
            guard let payload = await getJSONObject(url, headers: headers),
                  let rawTTML = payload["ttml"] as? String else { continue }
            let ttml = Self.unwrapTTML(rawTTML)
            guard !ttml.isEmpty else { continue }
            if let result = parseTTML(ttml, source: displayName(.betterLyrics), query: query, wordQuality: .syllable) {
                return result
            }
        }
        return nil
    }

    private func betterLyricsTiers(_ query: LyricsQuery) -> [[(String, String)]] {
        let d = Self.durationParam(query.duration)
        return [
            [("a", query.artist), ("s", query.title), ("al", query.album), ("d", d)],
            [("a", query.artist), ("s", query.title), ("d", d)],
            [("a", query.artist), ("s", query.title)]
        ]
    }

    private func betterLyricsHeaders() -> [String: String] {
        let key = (UserDefaults.standard.string(forKey: "betterLyricsApiKey") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? [:] : ["X-API-Key": key]
    }

    // MARK: - Unison

    private func fetchUnison(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let d = Self.durationParam(query.duration)
        let tiers: [[(String, String)]] = [
            [("artist", query.artist), ("song", query.title), ("album", query.album), ("duration", d)],
            [("artist", query.artist), ("song", query.title), ("duration", d)],
            [("artist", query.artist), ("song", query.title)]
        ]
        var seen = Set<String>()
        var urls: [URL] = []
        for endpoint in Self.unisonEndpoints {
            for params in tiers {
                guard let url = Self.buildURL(endpoint, params: params),
                      seen.insert(url.absoluteString).inserted else { continue }
                urls.append(url)
            }
        }
        for url in urls {
            guard let payload = await getJSONObject(url),
                  Self.boolValue(payload["success"]),
                  let data = payload["data"] as? [String: Any],
                  let lyricsText = data["lyrics"] as? String,
                  !lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let format = (data["format"] as? String ?? "").lowercased()
            switch format {
            case "ttml":
                let ttml = Self.unwrapTTML(lyricsText)
                if let result = parseTTML(ttml, source: displayName(.unison), query: query, wordQuality: .syllable) {
                    return result
                }
            case "lrc":
                let parsed = LRCParser.parse(Self.htmlUnescape(lyricsText))
                guard parsed.isSynced else { continue }
                if Self.hasWordTiming(parsed) {
                    let lyrics = Lyrics(synced: parsed.synced, plain: nil, source: displayName(.unison))
                    return RankedLyricsResult(lyrics: lyrics, quality: .word)
                }
                let lyrics = Self.lineOnly(parsed, source: displayName(.unison))
                if lyrics.isSynced {
                    return RankedLyricsResult(lyrics: lyrics, quality: .line)
                }
            case "plain":
                if let plain = Self.plainText(Self.htmlUnescape(lyricsText)) {
                    let lyrics = Lyrics(synced: [], plain: plain, source: displayName(.unison))
                    return RankedLyricsResult(lyrics: lyrics, quality: .plain)
                }
            default:
                continue
            }
        }
        return nil
    }

    // MARK: - BiniLyrics

    private func fetchBiniLyrics(_ query: LyricsQuery) async -> RankedLyricsResult? {
        var params: [(String, String)] = [("track", query.title), ("artist", query.artist)]
        let d = Self.durationParam(query.duration)
        if !d.isEmpty { params.append(("duration", d)) }
        if !query.album.isEmpty { params.append(("album", query.album)) }
        guard let url = Self.buildURL(Self.binilyricsEndpoint, params: params),
              let payload = await getJSONObject(url),
              let results = payload["results"] as? [[String: Any]] else { return nil }
        var best: [String: Any]?
        var bestScore = 0.0
        for item in results {
            let score = Self.matchScore(
                candidateTitle: Self.stringValue(item["track_name"]),
                candidateArtist: Self.stringValue(item["artist_name"]),
                candidateAlbum: Self.stringValue(item["album_name"]),
                candidateDuration: Self.doubleValue(item["duration"]) ?? 0,
                title: query.title,
                artist: query.artist,
                album: query.album,
                duration: query.duration
            )
            if score > bestScore {
                best = item
                bestScore = score
            }
        }
        guard let candidate = best, bestScore >= 0.55 else { return nil }
        let lyricsURLString = Self.stringValue(candidate["lyricsUrl"])
        guard let lyricsURL = URL(string: lyricsURLString), Self.isAllowedBiniURL(lyricsURL) else { return nil }
        guard let ttml = await getText(lyricsURL), !ttml.isEmpty else { return nil }
        return parseTTML(ttml, source: displayName(.binilyrics), query: query, wordQuality: .syllable)
    }

    // MARK: - Better Lyrics Portato (QRC)

    private func fetchPortato(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let headers = betterLyricsHeaders()
        var seen = Set<String>()
        for params in betterLyricsTiers(query) {
            guard let url = Self.buildURL(Self.portatoEndpoint, params: params),
                  seen.insert(url.absoluteString).inserted else { continue }
            guard let payload = await getJSONObject(url, headers: headers),
                  let qrc = payload["lyrics"] as? String,
                  !qrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let lines = Self.parseQRC(qrc)
            var cleaned: [TimedLineData] = []
            for line in lines {
                let text = Self.joinWords(line.words)
                if Self.isCreditLine(text) { continue }
                let lowerText = text.lowercased()
                if cleaned.isEmpty,
                   !query.title.isEmpty,
                   !query.artist.isEmpty,
                   lowerText.contains(query.title.lowercased()),
                   lowerText.contains(query.artist.lowercased()) {
                    continue
                }
                cleaned.append(line)
            }
            guard let lyrics = Self.lyricsFromTimedLines(cleaned, source: displayName(.portato)) else { continue }
            return RankedLyricsResult(lyrics: lyrics, quality: .word)
        }
        return nil
    }

    // MARK: - Better Lyrics Legato (LRC)

    private func fetchLegato(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let headers = betterLyricsHeaders()
        guard let url = Self.buildURL(Self.legatoEndpoint, params: [("a", query.artist), ("s", query.title)]),
              let payload = await getJSONObject(url, headers: headers),
              var lyricsText = payload["lyrics"] as? String,
              !lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let trimmed = lyricsText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let raw = try? JSONSerialization.jsonObject(with: data),
           let nested = raw as? [String: Any],
           let inner = nested["lyrics"] as? String,
           !inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lyricsText = inner
        }
        let parsed = LRCParser.parse(Self.htmlUnescape(lyricsText))
        guard parsed.isSynced else { return nil }
        let lyrics = Self.lineOnly(parsed, source: displayName(.legato))
        return RankedLyricsResult(lyrics: lyrics, quality: .line)
    }

    // MARK: - lrc.red

    private func fetchLrcRed(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let base = lrcRedBaseURL
        var hits: [[String: Any]] = []
        let combined = "\(query.artist) \(query.title)".trimmingCharacters(in: .whitespacesAndNewlines)
        var seenQueries = Set<String>()
        for q in [combined, query.title] where !q.isEmpty && seenQueries.insert(q).inserted {
            guard let url = Self.buildURL(base.appendingPathComponent("search.json").absoluteString, params: [("q", q)]),
                  let payload = await getJSONObject(url),
                  let array = payload["hits"] as? [[String: Any]] else { continue }
            if !array.isEmpty {
                hits = array
                break
            }
        }
        guard !hits.isEmpty else { return nil }
        var candidates: [(score: Double, hit: [String: Any])] = []
        for item in hits {
            let score = Self.matchScore(
                candidateTitle: Self.stringValue(item["title"]),
                candidateArtist: Self.stringValue(item["artist"]),
                candidateAlbum: Self.stringValue(item["album"]),
                candidateDuration: Self.doubleValue(item["duration"]) ?? 0,
                title: query.title,
                artist: query.artist,
                album: query.album,
                duration: query.duration
            )
            if score >= 0.55 { candidates.append((score, item)) }
        }
        candidates.sort { $0.score > $1.score }
        for candidate in candidates.prefix(5) {
            let isrcRaw = Self.stringValue(candidate.hit["isrc"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.isValidISRC(isrcRaw) else { continue }
            let isrc = isrcRaw.uppercased()
            let metadataURL = base.appendingPathComponent("s").appendingPathComponent("\(isrc).json")
            guard let metadata = await getJSONObject(metadataURL) else { continue }
            let sync = (metadata["sync"] as? String ?? "").lowercased()
            guard sync == "word" || sync == "line" else { continue }
            let files = metadata["files"] as? [String: Any]
            var lyricsURLString = (files?["ttml"] as? String) ?? ""
            if lyricsURLString.isEmpty {
                lyricsURLString = base.appendingPathComponent("s").appendingPathComponent("\(isrc).ttml").absoluteString
            }
            guard let lyricsURL = URL(string: lyricsURLString), Self.isLrcRedURL(lyricsURL) else { continue }
            guard let ttml = await getText(lyricsURL), !ttml.isEmpty else { continue }
            if let result = parseTTML(ttml, source: displayName(.lrcRed), query: query, wordQuality: .word) {
                return result
            }
        }
        return nil
    }

    // MARK: - LRCLib

    private func fetchLrclib(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let base = lrclibBaseURL
        var exactParams: [(String, String)] = [("artist_name", query.artist), ("track_name", query.title)]
        if !query.album.isEmpty { exactParams.append(("album_name", query.album)) }
        let duration = Self.durationParam(query.duration)
        if !duration.isEmpty { exactParams.append(("duration", duration)) }
        if let url = Self.buildURL(base.appendingPathComponent("get").absoluteString, params: exactParams),
           let payload = await getJSONObject(url),
           let result = Self.buildLrclibResult(payload, query: query) {
            let itemTitle = Self.stringValue(payload["trackName"])
            let itemArtist = Self.stringValue(payload["artistName"])
            if itemTitle.isEmpty || itemArtist.isEmpty {
                return result
            }
            let score = Self.matchScore(
                candidateTitle: itemTitle,
                candidateArtist: itemArtist,
                candidateAlbum: Self.stringValue(payload["albumName"]),
                candidateDuration: Self.doubleValue(payload["duration"]) ?? 0,
                title: query.title,
                artist: query.artist,
                album: query.album,
                duration: query.duration
            )
            if score >= 0.55 { return result }
        }

        var searches: [[(String, String)]] = []
        if !query.artist.isEmpty {
            searches.append([("track_name", query.title), ("artist_name", query.artist)])
        }
        let combined = "\(query.artist) \(query.title)".trimmingCharacters(in: .whitespacesAndNewlines)
        if !combined.isEmpty { searches.append([("q", combined)]) }
        if !query.title.isEmpty { searches.append([("q", query.title)]) }
        var bestResult: RankedLyricsResult?
        var bestScore = 0.0
        var seenQueries = Set<String>()
        for params in searches {
            guard let url = Self.buildURL(base.appendingPathComponent("search").absoluteString, params: params),
                  seenQueries.insert(url.absoluteString).inserted else { continue }
            let rawItems = (await getJSONArray(url)) ?? []
            for rawItem in rawItems {
                guard let item = rawItem as? [String: Any] else { continue }
                let synced = Self.stringValue(item["syncedLyrics"])
                let plain = Self.stringValue(item["plainLyrics"])
                if synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let score = Self.matchScore(
                    candidateTitle: Self.stringValue(item["trackName"]),
                    candidateArtist: Self.stringValue(item["artistName"]),
                    candidateAlbum: Self.stringValue(item["albumName"]),
                    candidateDuration: Self.doubleValue(item["duration"]) ?? 0,
                    title: query.title,
                    artist: query.artist,
                    album: query.album,
                    duration: query.duration
                )
                guard score > bestScore, let result = Self.buildLrclibResult(item, query: query) else { continue }
                bestResult = result
                bestScore = score
            }
        }
        if let bestResult, bestScore >= 0.45 { return bestResult }
        return nil
    }

    static func buildLrclibResult(_ item: [String: Any], query: LyricsQuery) -> RankedLyricsResult? {
        let source = displayNames[.lrclib] ?? "LRCLib"
        let syncedRaw = stringValue(item["syncedLyrics"])
        if !syncedRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LRCParser.parse(htmlUnescape(syncedRaw))
            if parsed.isSynced {
                let lyrics = lineOnly(parsed, source: source)
                return RankedLyricsResult(lyrics: lyrics, quality: .line)
            }
        }
        let plainRaw = stringValue(item["plainLyrics"])
        if !plainRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let plain = plainText(plainRaw) {
            return RankedLyricsResult(
                lyrics: Lyrics(synced: [], plain: plain, source: source),
                quality: .plain
            )
        }
        if boolValue(item["instrumental"]) {
            let lyrics = Lyrics(
                synced: [LyricLine(time: 0, text: "Instrumental")],
                plain: nil,
                source: source
            )
            return RankedLyricsResult(lyrics: lyrics, quality: .line)
        }
        return nil
    }

    // MARK: - Musixmatch

    private func fetchMusixmatch(_ query: LyricsQuery) async -> RankedLyricsResult? {
        let token = await musixmatchUserToken()
        guard !token.isEmpty else { return nil }
        let headers = musixmatchHeaders()
        var searchParams: [(String, String)] = [
            ("q_track", query.title),
            ("q_artist", query.artist),
            ("page_size", "5"),
            ("s_track_rating", "desc"),
            ("usertoken", token),
            ("format", "json"),
            ("app_id", Self.musixmatchAppID)
        ]
        let duration = Self.durationParam(query.duration)
        if !duration.isEmpty { searchParams.append(("q_duration", duration)) }
        guard let searchURL = Self.buildURL("\(Self.musixmatchEndpoint)/track.search", params: searchParams),
              let searchPayload = await getJSONObject(searchURL, headers: headers) else { return nil }
        if Self.musixmatchRejected(searchPayload) {
            clearMusixmatchToken()
            return nil
        }
        let trackList = ((searchPayload["message"] as? [String: Any])?["body"] as? [String: Any])?["track_list"] as? [[String: Any]] ?? []
        var bestTrack: [String: Any]?
        var bestScore = 0.0
        for item in trackList {
            guard let track = item["track"] as? [String: Any],
                  let trackID = Self.int64Value(track["track_id"]), trackID > 0 else { continue }
            let score = Self.matchScore(
                candidateTitle: Self.stringValue(track["track_name"]),
                candidateArtist: Self.stringValue(track["artist_name"]),
                candidateAlbum: "",
                candidateDuration: Self.doubleValue(track["track_length"]) ?? 0,
                title: query.title,
                artist: query.artist,
                album: query.album,
                duration: query.duration
            )
            if score > bestScore {
                bestTrack = track
                bestScore = score
            }
        }
        guard let track = bestTrack, bestScore >= 0.55,
              let trackID = Self.int64Value(track["track_id"]) else { return nil }
        let macroParams: [(String, String)] = [
            ("namespace", "lyrics_richsynched"),
            ("optional_calls", "track.richsync"),
            ("subtitle_format", "lrc"),
            ("track_id", String(trackID)),
            ("f_subtitle_length_max_deviation", "40"),
            ("usertoken", token),
            ("format", "json"),
            ("app_id", Self.musixmatchAppID)
        ]
        guard let macroURL = Self.buildURL("\(Self.musixmatchEndpoint)/macro.subtitles.get", params: macroParams),
              let macroPayload = await getJSONObject(macroURL, headers: headers) else { return nil }
        if Self.musixmatchRejected(macroPayload) {
            clearMusixmatchToken()
            return nil
        }
        let macroCallsRaw = ((macroPayload["message"] as? [String: Any])?["body"] as? [String: Any])?["macro_calls"]
        let calls: [String: Any]?
        if let dict = macroCallsRaw as? [String: Any] {
            calls = dict
        } else if let array = macroCallsRaw as? [[String: Any]] {
            var merged: [String: Any] = [:]
            for item in array {
                for (key, value) in item { merged[key] = value }
            }
            calls = merged
        } else {
            calls = nil
        }
        guard let calls else { return nil }
        let source = displayName(.musixmatch)
        var richsyncBody: String?
        if let body = Self.macroBody(calls, key: "track.richsync.get", field: "richsync_body") as? String,
           !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            richsyncBody = body
        } else if let richsync = Self.macroBody(calls, key: "track.richsync.get", field: "richsync") as? [String: Any],
                  let body = richsync["richsync_body"] as? String,
                  !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            richsyncBody = body
        }
        if let richsyncBody {
            let lines = Self.parseRichsync(richsyncBody)
            if let lyrics = Self.lyricsFromTimedLines(lines, source: source) {
                return RankedLyricsResult(lyrics: lyrics, quality: .word)
            }
        }
        if let list = Self.macroBody(calls, key: "track.subtitles.get", field: "subtitle_list") as? [[String: Any]],
           let first = list.first {
            let subtitle = (first["subtitle"] as? [String: Any]) ?? first
            if let body = subtitle["subtitle_body"] as? String,
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let parsed = LRCParser.parse(Self.htmlUnescape(body))
                if parsed.isSynced {
                    let lyrics = Self.lineOnly(parsed, source: source)
                    return RankedLyricsResult(lyrics: lyrics, quality: .line)
                }
            }
        }
        return nil
    }

    private func musixmatchHeaders() -> [String: String] {
        [
            "Accept": "application/json",
            "User-Agent": Self.musixmatchUserAgent,
            "Cookie": "AWSELB=0; AWSELBCORS=0"
        ]
    }

    private func musixmatchUserToken() async -> String {
        let configured = (UserDefaults.standard.string(forKey: "musixmatchUserToken") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty { return configured }
        if let token = musixmatchToken, let at = musixmatchTokenAt,
           !token.isEmpty, Date().timeIntervalSince(at) < Self.musixmatchTokenTTL {
            return token
        }
        let saved = UserDefaults.standard.string(forKey: "prism.musixmatchToken") ?? ""
        let savedAt = UserDefaults.standard.double(forKey: "prism.musixmatchTokenAt")
        if !saved.isEmpty, savedAt > 0,
           Date().timeIntervalSince1970 - savedAt < Self.musixmatchTokenTTL {
            musixmatchToken = saved
            musixmatchTokenAt = Date(timeIntervalSince1970: savedAt)
            return saved
        }
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        guard let url = Self.buildURL("\(Self.musixmatchEndpoint)/token.get", params: [
            ("app_id", Self.musixmatchAppID),
            ("user_language", "en"),
            ("t", nonce)
        ]),
              let payload = await getJSONObject(url, headers: musixmatchHeaders()),
              let message = payload["message"] as? [String: Any],
              let body = message["body"] as? [String: Any],
              let token = body["user_token"] as? String,
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        musixmatchToken = token
        musixmatchTokenAt = Date()
        UserDefaults.standard.set(token, forKey: "prism.musixmatchToken")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "prism.musixmatchTokenAt")
        return token
    }

    private func clearMusixmatchToken() {
        musixmatchToken = nil
        musixmatchTokenAt = nil
        UserDefaults.standard.removeObject(forKey: "prism.musixmatchToken")
        UserDefaults.standard.removeObject(forKey: "prism.musixmatchTokenAt")
    }

    static func musixmatchRejected(_ payload: [String: Any]) -> Bool {
        guard let message = payload["message"] as? [String: Any],
              let header = message["header"] as? [String: Any] else { return false }
        let status = int64Value(header["status_code"]) ?? 0
        let hint = (header["hint"] as? String ?? "").lowercased()
        return status == 401 || status == 403 || hint == "captcha"
    }

    static func macroBody(_ calls: [String: Any], key: String, field: String) -> Any? {
        guard let macro = calls[key] as? [String: Any] else { return nil }
        let body: [String: Any]?
        if let message = macro["message"] as? [String: Any],
           let nested = message["body"] as? [String: Any] {
            body = nested
        } else if let flat = macro["body"] as? [String: Any] {
            body = flat
        } else {
            body = nil
        }
        return body?[field]
    }

    // MARK: - HTTP

    private func data(for url: URL, timeout: TimeInterval? = nil, headers: [String: String] = [:]) async -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout ?? Self.requestTimeout
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, application/xml", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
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

    private func getJSON(_ url: URL, timeout: TimeInterval? = nil, headers: [String: String] = [:]) async -> Any? {
        guard let data = await data(for: url, timeout: timeout, headers: headers) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func getJSONObject(_ url: URL, timeout: TimeInterval? = nil, headers: [String: String] = [:]) async -> [String: Any]? {
        guard let raw = await getJSON(url, timeout: timeout, headers: headers) else { return nil }
        return raw as? [String: Any]
    }

    private func getJSONArray(_ url: URL, timeout: TimeInterval? = nil, headers: [String: String] = [:]) async -> [Any]? {
        guard let raw = await getJSON(url, timeout: timeout, headers: headers) else { return nil }
        return raw as? [Any]
    }

    private func getText(_ url: URL, timeout: TimeInterval? = nil, headers: [String: String] = [:]) async -> String? {
        guard let data = await data(for: url, timeout: timeout, headers: headers) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    // MARK: - TTML / timed line builders

    private func parseTTML(
        _ xml: String,
        source: String,
        query: LyricsQuery,
        wordQuality: LyricsSyncQuality
    ) -> RankedLyricsResult? {
        let parsed = TTMLParser.parseDocument(xml, source: source)
        guard parsed.lyrics.isSynced else { return nil }
        guard Self.durationOK(parsed.duration ?? 0, query.duration) else { return nil }
        let quality: LyricsSyncQuality = Self.hasWordTiming(parsed.lyrics) ? wordQuality : .line
        return RankedLyricsResult(lyrics: parsed.lyrics, quality: quality)
    }

    static func hasWordTiming(_ lyrics: Lyrics) -> Bool {
        lyrics.synced.contains { line in
            line.parts.filter { $0.endTime > $0.time + 0.001 }.count > 1
        }
    }

    static func lineOnly(_ lyrics: Lyrics, source: String) -> Lyrics {
        let lines = lyrics.synced.map {
            LyricLine(
                time: $0.time,
                text: $0.text,
                endTime: $0.endTime,
                parts: [],
                isBackground: $0.isBackground
            )
        }
        return Lyrics(synced: lines, plain: lyrics.plain, source: source)
    }

    static func plainText(_ raw: String) -> String? {
        let metadataPattern = #"^\s*\[[^\]]+\]\s*$"#
        let lines = raw.components(separatedBy: .newlines).compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.range(of: metadataPattern, options: .regularExpression) != nil { return nil }
            return trimmed
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func joinWords(_ words: [TimedWord]) -> String {
        var result = ""
        for (index, word) in words.enumerated() {
            if index > 0, !word.glue { result.append(" ") }
            result.append(word.text)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func lyricsFromTimedLines(_ lines: [TimedLineData], source: String) -> Lyrics? {
        var result: [LyricLine] = []
        for line in lines {
            let words = line.words.compactMap { word -> TimedWord? in
                let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let start = max(0, word.start)
                return TimedWord(text: text, start: start, end: max(start, word.end), glue: word.glue)
            }
            guard !words.isEmpty else { continue }
            let fullText = joinWords(words)
            guard !fullText.isEmpty else { continue }
            let maxWordEnd = words.map(\.end).max() ?? line.end
            let lineEnd = max(line.end, maxWordEnd)
            var parts: [LyricPart] = []
            for (index, word) in words.enumerated() {
                let hasNext = index + 1 < words.count
                let trailingSpace = hasNext && !words[index + 1].glue
                parts.append(
                    LyricPart(
                        time: word.start,
                        endTime: max(word.start, word.end),
                        text: word.text + (trailingSpace ? " " : "")
                    )
                )
            }
            result.append(
                LyricLine(
                    time: max(0, line.start),
                    text: fullText,
                    endTime: lineEnd > line.start ? lineEnd : nil,
                    parts: parts
                )
            )
        }
        guard !result.isEmpty else { return nil }
        return Lyrics(synced: result, plain: nil, source: source)
    }

    // MARK: - Richsync / QRC parsing

    static func parseRichsync(_ text: String) -> [TimedLineData] {
        guard let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let chunks = raw as? [[String: Any]] else { return [] }
        var lines: [TimedLineData] = []
        for chunk in chunks {
            let start = doubleValue(chunk["ts"]) ?? 0
            let end = doubleValue(chunk["te"]) ?? start
            let tokens = chunk["l"] as? [[String: Any]] ?? []
            var words: [TimedWord] = []
            var pendingSpace = true
            for (index, token) in tokens.enumerated() {
                let rawText = htmlUnescape(stringValue(token["c"]))
                if rawText.isEmpty { continue }
                let offset = doubleValue(token["o"]) ?? 0
                let wordStart = start + offset
                var wordEnd = end
                if index + 1 < tokens.count, let nextOffset = doubleValue(tokens[index + 1]["o"]) {
                    wordEnd = start + nextOffset
                }
                if wordEnd <= wordStart { wordEnd = wordStart + 0.04 }
                let stripped = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !stripped.isEmpty {
                    let startsWithSpace = rawText.first?.isWhitespace ?? true
                    let glue = !words.isEmpty && !pendingSpace && !startsWithSpace
                    words.append(TimedWord(text: stripped, start: wordStart, end: wordEnd, glue: glue))
                }
                let endsWithSpace = rawText.last?.isWhitespace ?? false
                pendingSpace = endsWithSpace || stripped.isEmpty
            }
            guard !words.isEmpty else { continue }
            let lineEnd = end <= start ? (words.map(\.end).max() ?? start) : end
            lines.append(TimedLineData(start: start, end: lineEnd, words: words))
        }
        return lines
    }

    static func qrcContent(_ document: String) -> String {
        if !document.contains("QrcInfos") { return document }
        guard let regex = try? NSRegularExpression(
            pattern: #"LyricContent\s*=\s*(["'])(.*?)\1"#,
            options: [.dotMatchesLineSeparators]
        ) else { return "" }
        let ns = document as NSString
        guard let match = regex.firstMatch(in: document, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3 else { return "" }
        return htmlUnescape(ns.substring(with: match.range(at: 2)))
    }

    static func parseQRC(_ document: String) -> [TimedLineData] {
        let content = qrcContent(document)
        guard !content.isEmpty else { return [] }
        var offset = 0.0
        let offsetRegex = try? NSRegularExpression(pattern: #"^\s*\[offset:([+-]?\d+)\]\s*$"#)
        for raw in content.components(separatedBy: .newlines) {
            let ns = raw as NSString
            if let match = offsetRegex?.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2,
               let value = Int64(ns.substring(with: match.range(at: 1))) {
                offset = Double(value) / 1000.0
            }
        }
        let lineRegex = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
        let wordRegex = try? NSRegularExpression(pattern: #"\((\d+),(\d+)(?:,\d+)?\)"#)
        var lines: [TimedLineData] = []
        for raw in content.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let ns = trimmed as NSString
            guard let match = lineRegex?.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                  match.numberOfRanges >= 4,
                  let startMs = Int64(ns.substring(with: match.range(at: 1))),
                  let durMs = Int64(ns.substring(with: match.range(at: 2))) else { continue }
            let lineStart = Double(startMs) / 1000.0 + offset
            let lineEnd = lineStart + Double(durMs) / 1000.0
            let body = ns.substring(with: match.range(at: 3))
            let bodyNS = body as NSString
            var words: [TimedWord] = []
            var pendingSpace = true
            var position = 0
            if let wordRegex {
                let matches = wordRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
                for wordMatch in matches {
                    guard wordMatch.range.location >= position,
                          wordMatch.numberOfRanges >= 3,
                          let startMs = Int64(bodyNS.substring(with: wordMatch.range(at: 1))),
                          let durMs = Int64(bodyNS.substring(with: wordMatch.range(at: 2))) else { continue }
                    let chunk = bodyNS.substring(with: NSRange(location: position, length: wordMatch.range.location - position))
                    position = wordMatch.range.location + wordMatch.range.length
                    let start = Double(startMs) / 1000.0 + offset
                    let end = start + Double(durMs) / 1000.0
                    let text = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty {
                        pendingSpace = true
                        continue
                    }
                    let startsWithSpace = chunk.first?.isWhitespace ?? true
                    let glue = !words.isEmpty && !pendingSpace && !startsWithSpace
                    words.append(TimedWord(text: text, start: start, end: end, glue: glue))
                    pendingSpace = chunk.last?.isWhitespace ?? false
                }
            }
            if words.isEmpty {
                let trailing = bodyNS.substring(from: position).trimmingCharacters(in: .whitespacesAndNewlines)
                if trailing.isEmpty { continue }
                if lines.contains(where: { abs($0.start - lineStart) < 0.01 }) { continue }
                words.append(TimedWord(text: trailing, start: lineStart, end: lineEnd, glue: false))
            }
            lines.append(TimedLineData(start: lineStart, end: lineEnd, words: words))
        }
        return lines
    }

    // MARK: - Matching / cleaning helpers

    static func guessArtistTitle(title: String, artist: String) -> (artist: String, title: String) {
        var cleanArtistValue = cleanArtist(artist)
        var cleanTitleValue = cleanTitle(title)
        if cleanArtistValue.isEmpty {
            for separator in [" - ", " – ", " — ", " | "] {
                guard let range = cleanTitleValue.range(of: separator) else { continue }
                let left = String(cleanTitleValue[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(cleanTitleValue[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty, !right.isEmpty {
                    cleanArtistValue = left
                    cleanTitleValue = right
                    break
                }
            }
        }
        return (cleanArtistValue, cleanTitleValue)
    }

    static func cleanArtist(_ raw: String) -> String {
        var value = raw.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(of: #"\s*-\s*topic\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        value = value.replacingOccurrences(of: #"\s+vevo\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        value = value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " -–—|\t"))
    }

    static func cleanTitle(_ raw: String) -> String {
        var value = raw.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        value = TrackQuery.cleanTitle(value)
        value = value.replacingOccurrences(of: titleNoisePattern, with: "", options: [.regularExpression, .caseInsensitive])
        value = value.replacingOccurrences(of: #"\s*-\s*topic\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        value = value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " -–—|\t"))
    }

    static func normalize(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        var result = ""
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func bigrams(_ value: String) -> Set<String> {
        let characters = Array(value)
        if characters.isEmpty { return [] }
        if characters.count == 1 { return [String(characters[0])] }
        var result = Set<String>()
        for index in 0..<(characters.count - 1) {
            result.insert(String(characters[index...index + 1]))
        }
        return result
    }

    static func similarity(_ first: String, _ second: String) -> Double {
        if first == second { return 1.0 }
        if first.isEmpty || second.isEmpty { return 0.0 }
        if first.contains(second) || second.contains(first) { return 0.82 }
        let a = bigrams(first)
        let b = bigrams(second)
        if a.isEmpty || b.isEmpty { return 0.0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        return union > 0 ? Double(intersection) / Double(union) : 0.0
    }

    static func matchScore(
        candidateTitle: String,
        candidateArtist: String,
        candidateAlbum: String,
        candidateDuration: Double,
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) -> Double {
        let queryTitle = normalize(cleanTitle(title))
        let queryArtist = normalize(cleanArtist(artist))
        let titleScore = similarity(queryTitle, normalize(cleanTitle(candidateTitle)))
        guard titleScore > 0 else { return 0 }
        var artistScore = 0.5
        if !queryArtist.isEmpty {
            artistScore = similarity(queryArtist, normalize(cleanArtist(candidateArtist)))
            if artistScore < 0.45 { return 0 }
        }
        var score = titleScore * 0.60 + artistScore * 0.30
        if duration > 0, candidateDuration > 0 {
            let delta = abs(duration - candidateDuration)
            if delta > 3.0 { return 0 }
            score += 0.10 * (1.0 - delta / 3.0)
        }
        if !album.isEmpty, !candidateAlbum.isEmpty, normalize(album) == normalize(candidateAlbum) {
            score += 0.03
        }
        let lowered = "\(candidateTitle) \(candidateAlbum)".lowercased()
        let variantWords = ["live", "remix", "instrumental", "karaoke"]
        if variantWords.contains(where: { lowered.contains($0) }) {
            let queryNorm = normalize(title)
            if !["live", "remix", "instrumental"].contains(where: { queryNorm.contains($0) }) {
                score -= 0.12
            }
        }
        return score
    }

    static func durationOK(_ parsed: Double, _ track: Double) -> Bool {
        if parsed <= 0 || track <= 0 { return true }
        let tolerance = max(6.0, track * 0.05)
        return abs(parsed - track) <= tolerance
    }

    static func durationParam(_ duration: Double) -> String {
        guard duration > 0 else { return "" }
        return String(Int(duration.rounded()))
    }

    static func isValidISRC(_ value: String) -> Bool {
        guard value.count == 12 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
        }
    }

    static func isAllowedBiniURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "lrc.red" || host.hasSuffix(".lrc.red") || host == "lyrics-api.binimum.org"
    }

    static func isLrcRedURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "lrc.red" || host.hasSuffix(".lrc.red")
    }

    static func unwrapTTML(_ value: String) -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("{"), let data = text.data(using: .utf8) else { return text }
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let object = raw as? [String: Any],
              let ttml = object["ttml"] as? String,
              !ttml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }
        return ttml.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isCreditLine(_ text: String) -> Bool {
        if text.range(of: creditPattern, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if text.range(of: creditPatternCJK, options: [.regularExpression]) != nil { return true }
        return false
    }

    static func buildURL(_ base: String, params: [(String, String)]) -> URL? {
        guard var components = URLComponents(string: base) else { return nil }
        var items = components.queryItems ?? []
        for (key, value) in params where !value.isEmpty {
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.url
    }

    // MARK: - Small value helpers

    static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let string = value as? String { return Double(string) }
        return nil
    }

    static func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let int = value as? Int { return Int64(int) }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    static func stringValue(_ value: Any?) -> String {
        value as? String ?? ""
    }

    static func boolValue(_ value: Any?) -> Bool {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return false
    }

    static func htmlUnescape(_ raw: String) -> String {
        var value = raw
        if let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#) {
            let ns = value as NSString
            let matches = regex.matches(in: value, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                guard match.numberOfRanges >= 2 else { continue }
                let token = ns.substring(with: match.range(at: 1))
                let scalarValue: UInt32?
                if token.lowercased().hasPrefix("x") {
                    scalarValue = UInt32(token.dropFirst(), radix: 16)
                } else {
                    scalarValue = UInt32(token, radix: 10)
                }
                guard let scalarValue, let scalar = Unicode.Scalar(scalarValue) else { continue }
                var character = ""
                character.unicodeScalars.append(scalar)
                value = (value as NSString).replacingCharacters(in: match.range, with: character)
            }
        }
        let entities: [(String, String)] = [
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in entities {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        return value
    }
}
