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

    private let session: URLSession
    private let cookie: @Sendable () -> String?

    public init(session: URLSession = .shared, cookie: @escaping @Sendable () -> String? = { nil }) {
        self.session = session
        self.cookie = cookie
    }

    // MARK: - Public API

    public func search(query: String) async throws -> SearchResults {
        let data = try await post(endpoint: "search", body: ["query": query])
        return try InnerTubeParser.parseSearch(data)
    }

    // MARK: - Transport

    func post(endpoint: String, body: [String: Any]) async throws -> Data {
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
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let cookie = cookie(), let normalized = CookieHeader.normalize(cookie) {
            request.setValue(normalized, forHTTPHeaderField: "Cookie")
        }

        var payload = body
        payload["context"] = [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": Self.webClientVersion,
                "hl": "en",
                "gl": "US"
            ]
        ]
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
