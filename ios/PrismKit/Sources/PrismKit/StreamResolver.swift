import Foundation

public enum AudioQuality: String, CaseIterable, Codable, Sendable {
    case high
    case normal
}

public struct ResolvedStream: Equatable, Sendable {
    public let url: URL
    public let mimeType: String
    public let bitrate: Int
    /// Total media size from the player response, when known. Lets the resource loader answer
    /// content-information probes immediately instead of opening an extra connection.
    public let contentLength: Int64?

    public init(url: URL, mimeType: String, bitrate: Int, contentLength: Int64? = nil) {
        self.url = url
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.contentLength = contentLength
    }
}

public struct SignatureCipher: Equatable, Sendable {
    public let url: URL
    public let s: String
    public let sp: String

    public init(url: URL, s: String, sp: String) {
        self.url = url
        self.s = s
        self.sp = sp
    }
}

public enum StreamResolverError: Error, Equatable {
    case noFormats
    case unsupportedCipher
    case decipherFailed
    case network(String)
}

public protocol PlayerJSProviding: Sendable {
    func playerJS(for url: URL) async throws -> String
}

public struct HTTPPlayerJSFetcher: PlayerJSProviding {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func playerJS(for url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(
            "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw StreamResolverError.network("player JS HTTP error")
        }
        guard let js = String(data: data, encoding: .utf8) else {
            throw StreamResolverError.network("player JS was not UTF-8 text")
        }
        return js
    }
}

public final class StreamResolver: @unchecked Sendable {
    private let jsProvider: any PlayerJSProviding
    private let lock = NSLock()
    private var jsCache: [URL: String] = [:]

    public init(jsProvider: any PlayerJSProviding = HTTPPlayerJSFetcher()) {
        self.jsProvider = jsProvider
    }

    public func resolve(_ info: PlayerInfo, quality: AudioQuality = .high) async throws -> ResolvedStream {
        guard let format = Self.selectBestFormat(info.formats, quality: quality) else {
            throw StreamResolverError.noFormats
        }
        return try await resolveFormat(format, info: info)
    }

    /// Resolves a music video's stream. VISIONOS returns video and audio together as an HLS
    /// manifest, which AVPlayer plays natively; muxed progressive MP4 is the fallback.
    public func resolveVideo(_ info: PlayerInfo) async throws -> ResolvedStream {
        if let hls = info.hlsManifestURL {
            return ResolvedStream(
                url: hls,
                mimeType: "application/vnd.apple.mpegurl",
                bitrate: 0,
                contentLength: nil
            )
        }
        let muxed = info.formats.filter {
            !$0.isAudioOnly && ($0.url != nil || ($0.signatureCipher?.isEmpty == false))
        }
        guard let format = muxed.first else {
            throw StreamResolverError.noFormats
        }
        return try await resolveFormat(format, info: info)
    }

    private func resolveFormat(_ format: RawStreamFormat, info: PlayerInfo) async throws -> ResolvedStream {
        if let url = format.url {
            return ResolvedStream(
                url: url,
                mimeType: format.mimeType,
                bitrate: format.bitrate,
                contentLength: format.contentLength.map(Int64.init)
            )
        }

        guard let cipherString = format.signatureCipher,
              let cipher = Self.parseSignatureCipher(cipherString) else {
            throw StreamResolverError.unsupportedCipher
        }
        guard let jsURL = info.playerJSURL else {
            throw StreamResolverError.unsupportedCipher
        }

        let js: String
        do {
            js = try await cachedPlayerJS(for: jsURL)
        } catch let error as StreamResolverError {
            throw error
        } catch {
            throw StreamResolverError.network(error.localizedDescription)
        }

        let signature: String
        do {
            signature = try PlayerJSSolver.applyDecipher(cipher.s, playerJS: js)
        } catch {
            throw StreamResolverError.decipherFailed
        }

        guard var components = URLComponents(url: cipher.url, resolvingAgainstBaseURL: false) else {
            throw StreamResolverError.unsupportedCipher
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == cipher.sp }
        items.append(URLQueryItem(name: cipher.sp, value: signature))

        if let nValue = items.first(where: { $0.name == "n" })?.value,
           !nValue.isEmpty,
           let transformed = try? PlayerJSSolver.transformN(nValue, playerJS: js) {
            items.removeAll { $0.name == "n" }
            items.append(URLQueryItem(name: "n", value: transformed))
        }

        components.queryItems = items
        guard let finalURL = components.url else {
            throw StreamResolverError.unsupportedCipher
        }
        return ResolvedStream(
            url: finalURL,
            mimeType: format.mimeType,
            bitrate: format.bitrate,
            contentLength: format.contentLength.map(Int64.init)
        )
    }

    private func cachedPlayerJS(for url: URL) async throws -> String {
        lock.lock()
        if let cached = jsCache[url] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let js = try await jsProvider.playerJS(for: url)
        lock.lock()
        jsCache[url] = js
        lock.unlock()
        return js
    }

    // MARK: - Pure helpers

    public static func selectBestFormat(
        _ formats: [RawStreamFormat],
        quality: AudioQuality = .high
    ) -> RawStreamFormat? {
        let playable = formats.filter { $0.url != nil || ($0.signatureCipher?.isEmpty == false) }
        guard !playable.isEmpty else { return nil }

        let audioOnly = playable.filter { $0.isAudioOnly && $0.mimeType.hasPrefix("audio/") }
        let muxed = playable.filter { !$0.isAudioOnly }

        let pool: [RawStreamFormat]
        if !audioOnly.isEmpty {
            let mp4 = audioOnly.filter { $0.mimeType.hasPrefix("audio/mp4") }
            pool = mp4.isEmpty ? audioOnly : mp4
        } else if !muxed.isEmpty {
            let mp4 = muxed.filter {
                $0.mimeType.hasPrefix("video/mp4") || $0.mimeType.hasPrefix("audio/mp4")
            }
            pool = mp4.isEmpty ? muxed : mp4
        } else {
            return nil
        }

        switch quality {
        case .high:
            return pool.max { lhs, rhs in
                if lhs.bitrate != rhs.bitrate { return lhs.bitrate < rhs.bitrate }
                return (lhs.contentLength ?? 0) < (rhs.contentLength ?? 0)
            }
        case .normal:
            let preferred = pool.filter { $0.bitrate >= 48_000 }
            let candidates = preferred.isEmpty ? pool : preferred
            return candidates.min { lhs, rhs in
                if lhs.bitrate != rhs.bitrate { return lhs.bitrate < rhs.bitrate }
                return (lhs.contentLength ?? 0) > (rhs.contentLength ?? 0)
            }
        }
    }

    public static func parseSignatureCipher(_ cipher: String) -> SignatureCipher? {
        guard !cipher.isEmpty,
              let components = URLComponents(string: "https://placeholder.invalid/?\(cipher)"),
              let queryItems = components.queryItems else {
            return nil
        }
        var values: [String: String] = [:]
        for item in queryItems where values[item.name] == nil {
            values[item.name] = item.value ?? ""
        }
        guard let urlString = values["url"],
              let url = URL(string: urlString),
              let s = values["s"],
              !s.isEmpty else {
            return nil
        }
        let sp = (values["sp"].flatMap { $0.isEmpty ? nil : $0 }) ?? "sig"
        return SignatureCipher(url: url, s: s, sp: sp)
    }

    /// One retry per track on item failure: explicit 403/410 refusals, and any item
    /// failure whose HTTP status is unknown (AVPlayer surfaces expired/refused streams as
    /// AVFoundation error codes such as -11800 rather than HTTP 403).
    public static func shouldRetry(statusCode: Int?, attempts: Int) -> Bool {
        guard attempts < 1 else { return false }
        guard let statusCode else { return true }
        return statusCode == 403 || statusCode == 410
    }
}
