import CryptoKit
import Foundation

public enum InnerTubeError: Error, Equatable {
    case http(Int)
    case badResponse
    case noResults
}

public actor InnerTubeClient {
    public static let webClientVersion = "1.20250101.00.00"
    public static let apiKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    static let userAgent = "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/604.1"
    static let visionOSUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    static let webClient: [String: Any] = [
        "clientName": "WEB_REMIX",
        "clientVersion": webClientVersion,
        "hl": "en",
        "gl": "US"
    ]

    /// Primary player client. With a `visitorData` value, VISIONOS returns direct,
    /// cipher-free audio URLs that are not capped at the first 1 MiB (the cap YouTube
    /// applies to IOS / ANDROID_VR media URLs under its PO-token policy).
    static let visionOSClient: [String: Any] = [
        "clientName": "VISIONOS",
        "clientVersion": "1.02",
        "deviceMake": "Apple",
        "deviceModel": "RealityDevice17,1",
        "osName": "visionOS",
        "osVersion": "26.5.23O471",
        "userAgent": visionOSUserAgent,
        "hl": "en",
        "timeZone": "UTC",
        "utcOffsetMinutes": 0
    ]

    /// Fallback player clients that return direct stream URLs without a cipher (their media
    /// URLs may be limited to the first 1 MiB by YouTube).
    static let playerClients: [[String: Any]] = [
        [
            "clientName": "IOS",
            "clientVersion": "20.10.4",
            "deviceMake": "Apple",
            "deviceModel": "iPhone16,2",
            "osName": "iPhone",
            "osVersion": "18.3.2.22D82",
            "hl": "en",
            "gl": "US"
        ],
        [
            "clientName": "ANDROID_VR",
            "clientVersion": "1.62.27",
            "deviceMake": "Oculus",
            "deviceModel": "Quest 3",
            "androidSdkVersion": 32,
            "osName": "Android",
            "osVersion": "12",
            "hl": "en",
            "gl": "US"
        ]
    ]

    private let session: URLSession
    private let cookie: @Sendable () -> String?
    private let region: @Sendable () -> String
    private let language: @Sendable () -> String
    private var visitorData: String?

    public init(
        session: URLSession = .shared,
        cookie: @escaping @Sendable () -> String? = { nil },
        region: @escaping @Sendable () -> String = { UserDefaults.standard.string(forKey: "regionCode") ?? "US" },
        language: @escaping @Sendable () -> String = { UserDefaults.standard.string(forKey: "contentLanguage") ?? "en" }
    ) {
        self.session = session
        self.cookie = cookie
        self.region = region
        self.language = language
    }

    // MARK: - Auth and locale helpers

    static func cookieValues(from header: String) -> [String: String] {
        var values: [String: String] = [:]
        for part in header.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let name = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, values[name] == nil {
                values[name] = value
            }
        }
        return values
    }

    /// Builds the `SAPISIDHASH` Authorization header that YouTube Music's web client sends
    /// with signed-in InnerTube requests (SHA-1 over timestamp, SAPISID cookie and origin).
    static func sapisidHash(
        cookieHeader: String,
        origin: String = "https://music.youtube.com",
        timestamp: Int = Int(Date().timeIntervalSince1970)
    ) -> String? {
        let values = cookieValues(from: cookieHeader)
        guard let sapisid = values["SAPISID"] ?? values["__Secure-3PAPISID"], !sapisid.isEmpty else {
            return nil
        }
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    static func normalizedRegion(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return value.count == 2 ? value : "US"
    }

    static func normalizedLanguage(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "en" : value
    }

    // MARK: - Public API

    public func search(query: String) async throws -> SearchResults {
        let data = try await post(endpoint: "search", body: ["query": query])
        return try InnerTubeParser.parseSearch(data)
    }

    public func home() async throws -> HomeFeed {
        let data = try await post(endpoint: "browse", body: ["browseId": "FEmusic_home"])
        return try InnerTubeParser.parseHome(data)
    }

    public func browse(browseId: String) async throws -> CollectionPage {
        let data = try await post(endpoint: "browse", body: ["browseId": browseId])
        return try InnerTubeParser.parseCollection(data)
    }

    public func library() async throws -> LibraryLanding {
        let data = try await post(endpoint: "browse", body: ["browseId": "FEmusic_library_landing"])
        return try InnerTubeParser.parseLibraryLanding(data)
    }

    public func player(videoId: String) async throws -> PlayerInfo {
        let body: [String: Any] = ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true]
        var lastError: Error = InnerTubeError.noResults

        // Primary: VISIONOS + visitorData (unrestricted direct audio URLs, no cipher).
        for attempt in 0..<2 {
            if let visitor = await ensureVisitorData(forceRefresh: attempt > 0) {
                var client = Self.visionOSClient
                client["visitorData"] = visitor
                do {
                    let data = try await post(endpoint: "player", body: body, client: client)
                    let info = try InnerTubeParser.parsePlayer(data)
                    if !info.formats.isEmpty {
                        return info
                    }
                    lastError = InnerTubeError.noResults
                } catch {
                    lastError = error
                }
            }
        }

        // Fallback: IOS / ANDROID_VR direct URLs.
        for client in Self.playerClients {
            do {
                let data = try await post(endpoint: "player", body: body, client: client)
                let info = try InnerTubeParser.parsePlayer(data)
                if !info.formats.isEmpty {
                    return info
                }
                lastError = InnerTubeError.noResults
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Obtains (and caches) the `visitorData` value that the VISIONOS player client needs.
    private func ensureVisitorData(forceRefresh: Bool = false) async -> String? {
        if !forceRefresh, let visitorData, !visitorData.isEmpty {
            return visitorData
        }
        guard let data = try? await post(endpoint: "browse", body: ["browseId": "FEmusic_home"], client: Self.webClient),
              let root = try? InnerTubeParser.jsonObject(data),
              let context = root["responseContext"] as? [String: Any],
              let value = context["visitorData"] as? String,
              !value.isEmpty else {
            return visitorData
        }
        visitorData = value
        return value
    }

    // MARK: - Transport

    func post(endpoint: String, body: [String: Any]) async throws -> Data {
        try await post(endpoint: endpoint, body: body, client: Self.webClient)
    }

    func post(endpoint: String, body: [String: Any], client: [String: Any]) async throws -> Data {
        var components = URLComponents(string: "https://music.youtube.com/youtubei/v1/\(endpoint)")!
        components.queryItems = [
            URLQueryItem(name: "prettyPrint", value: "false"),
            URLQueryItem(name: "key", value: Self.apiKey)
        ]
        guard let url = components.url else { throw InnerTubeError.badResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        let clientName = client["clientName"] as? String
        let headerUserAgent = clientName == "VISIONOS" ? Self.visionOSUserAgent : Self.userAgent
        request.setValue(headerUserAgent, forHTTPHeaderField: "User-Agent")
        if let cookie = cookie(), let normalized = CookieHeader.normalize(cookie) {
            request.setValue(normalized, forHTTPHeaderField: "Cookie")
            if let auth = Self.sapisidHash(cookieHeader: normalized) {
                request.setValue(auth, forHTTPHeaderField: "Authorization")
                request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
                request.setValue("https://music.youtube.com", forHTTPHeaderField: "X-Origin")
            }
        }

        var payload = body
        var effectiveClient = client
        effectiveClient["gl"] = Self.normalizedRegion(region())
        effectiveClient["hl"] = Self.normalizedLanguage(language())
        payload["context"] = ["client": effectiveClient]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw InnerTubeError.badResponse
        }
        guard http.statusCode == 200 else {
            throw InnerTubeError.http(http.statusCode)
        }
        return data
    }
}
