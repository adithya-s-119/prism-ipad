import XCTest
@testable import PrismKit

private struct FailingJSProvider: PlayerJSProviding {
    func playerJS(for url: URL) async throws -> String {
        throw StreamResolverError.network("must not fetch JS")
    }
}

private struct StaticJSProvider: PlayerJSProviding {
    let js: String
    func playerJS(for url: URL) async throws -> String { js }
}

final class StreamResolverTests: XCTestCase {
    private func fixtureString(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func makeFormat(
        itag: Int,
        url: String?,
        mime: String,
        bitrate: Int,
        audioOnly: Bool = true,
        length: Int? = nil
    ) -> RawStreamFormat {
        RawStreamFormat(
            itag: itag,
            url: url.flatMap { URL(string: $0) },
            signatureCipher: nil,
            mimeType: mime,
            bitrate: bitrate,
            contentLength: length,
            isAudioOnly: audioOnly
        )
    }

    // MARK: - Format selection

    func testSelectPrefersAudioOnlyMp4HighAndLow() {
        let formats = [
            makeFormat(itag: 140, url: "https://e/140", mime: "audio/mp4; codecs=\"mp4a.40.2\"", bitrate: 130677, length: 3449447),
            makeFormat(itag: 139, url: "https://e/139", mime: "audio/mp4; codecs=\"mp4a.40.5\"", bitrate: 50152, length: 1300631),
            makeFormat(itag: 251, url: "https://e/251", mime: "audio/webm; codecs=\"opus\"", bitrate: 136544, length: 3433755),
            makeFormat(itag: 18, url: "https://e/18", mime: "video/mp4; codecs=\"avc1\"", bitrate: 500000, audioOnly: false, length: 9000000)
        ]
        XCTAssertEqual(StreamResolver.selectBestFormat(formats, quality: .high)?.itag, 140)
        XCTAssertEqual(StreamResolver.selectBestFormat(formats, quality: .normal)?.itag, 139)
    }

    func testSelectFallsBackToMuxed() {
        let muxed = [
            makeFormat(itag: 18, url: "https://e/18", mime: "video/mp4; codecs=\"avc1, mp4a\"", bitrate: 500000, audioOnly: false),
            makeFormat(itag: 22, url: "https://e/22", mime: "video/mp4; codecs=\"avc1, mp4a\"", bitrate: 2000000, audioOnly: false)
        ]
        XCTAssertEqual(StreamResolver.selectBestFormat(muxed, quality: .high)?.itag, 22)
        XCTAssertEqual(StreamResolver.selectBestFormat(muxed, quality: .normal)?.itag, 18)
        XCTAssertNil(StreamResolver.selectBestFormat([], quality: .high))
        let unplayable = RawStreamFormat(
            itag: 999,
            url: nil,
            signatureCipher: nil,
            mimeType: "audio/mp4",
            bitrate: 128000,
            contentLength: nil,
            isAudioOnly: true
        )
        XCTAssertNil(StreamResolver.selectBestFormat([unplayable], quality: .high))
    }

    // MARK: - Cipher parsing

    func testParseSignatureCipher() throws {
        let cipher = try XCTUnwrap(
            StreamResolver.parseSignatureCipher(
                "s=ABC&sp=sig&url=https%3A%2F%2Fexample.com%2Fv%3Ffile%3Dx"
            )
        )
        XCTAssertEqual(cipher.url.absoluteString, "https://example.com/v?file=x")
        XCTAssertEqual(cipher.s, "ABC")
        XCTAssertEqual(cipher.sp, "sig")

        let defaulted = try XCTUnwrap(
            StreamResolver.parseSignatureCipher("s=abc&url=https%3A%2F%2Fexample.com%2Fv")
        )
        XCTAssertEqual(defaulted.sp, "sig")
        XCTAssertNil(StreamResolver.parseSignatureCipher("s=abc"))
        XCTAssertNil(StreamResolver.parseSignatureCipher("url=https%3A%2F%2Fexample.com%2Fv"))
        XCTAssertNil(StreamResolver.parseSignatureCipher(""))
    }

    func testShouldRetry() {
        XCTAssertTrue(StreamResolver.shouldRetry(statusCode: 403, attempts: 0))
        XCTAssertFalse(StreamResolver.shouldRetry(statusCode: 403, attempts: 1))
        XCTAssertFalse(StreamResolver.shouldRetry(statusCode: 404, attempts: 0))
        XCTAssertFalse(StreamResolver.shouldRetry(statusCode: 200, attempts: 0))
    }

    func testShouldRetryOnUnknownFailureOnce() {
        // AVPlayer reports expired/refused streams via AVFoundation error codes, not HTTP 403,
        // so any item failure without a recognized status gets one re-resolve attempt.
        XCTAssertTrue(StreamResolver.shouldRetry(statusCode: nil, attempts: 0))
        XCTAssertFalse(StreamResolver.shouldRetry(statusCode: nil, attempts: 1))
    }

    // MARK: - Player JS solver

    func testPlayerJSSolverSynthetic() throws {
        let js = try fixtureString("player_synthetic.js")
        XCTAssertEqual(try PlayerJSSolver.applyDecipher("abc123", playerJS: js), "321cba")
        XCTAssertEqual(try PlayerJSSolver.transformN("n123", playerJS: js), "enhanced_except_321n")
        XCTAssertThrowsError(try PlayerJSSolver.applyDecipher("abc", playerJS: "var other=function(a){return a};"))
        XCTAssertThrowsError(try PlayerJSSolver.transformN("n", playerJS: "var other=function(a){return a};"))
    }

    // MARK: - Resolve

    func testResolveUsesDirectUrlWithoutFetchingJS() async throws {
        let resolver = StreamResolver(jsProvider: FailingJSProvider())
        let info = PlayerInfo(
            videoId: "v",
            title: "t",
            artist: "a",
            durationSeconds: 10,
            formats: [makeFormat(itag: 140, url: "https://example.com/audio", mime: "audio/mp4", bitrate: 130677)],
            playerJSURL: URL(string: "https://example.com/base.js")
        )
        let stream = try await resolver.resolve(info, quality: .high)
        XCTAssertEqual(stream.url.absoluteString, "https://example.com/audio")
        XCTAssertEqual(stream.mimeType, "audio/mp4")
        XCTAssertEqual(stream.bitrate, 130677)
    }

    func testResolveCipherWithSyntheticJS() async throws {
        let js = try fixtureString("player_synthetic.js")
        let resolver = StreamResolver(jsProvider: StaticJSProvider(js: js))
        let cipher = "s=abc123&sp=sig&url=https%3A%2F%2Fexample.com%2Fvideoplayback%3Ffile%3Dx%26n%3Dn123"
        let formats = [
            RawStreamFormat(
                itag: 140,
                url: nil,
                signatureCipher: cipher,
                mimeType: "audio/mp4",
                bitrate: 130677,
                contentLength: 100,
                isAudioOnly: true
            )
        ]
        let info = PlayerInfo(
            videoId: "v",
            title: "t",
            artist: "a",
            durationSeconds: 10,
            formats: formats,
            playerJSURL: URL(string: "https://example.com/base.js")
        )
        let stream = try await resolver.resolve(info)
        let components = try XCTUnwrap(URLComponents(url: stream.url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["sig"], "321cba")
        XCTAssertEqual(items["n"], "enhanced_except_321n")
        XCTAssertEqual(items["file"], "x")
        XCTAssertNil(items["s"])
    }

    func testResolveThrowsNoFormats() async {
        let resolver = StreamResolver(jsProvider: FailingJSProvider())
        let empty = PlayerInfo(videoId: "v", title: "t", artist: "a", durationSeconds: nil, formats: [], playerJSURL: nil)
        do {
            _ = try await resolver.resolve(empty)
            XCTFail("expected noFormats")
        } catch {
            XCTAssertEqual(error as? StreamResolverError, .noFormats)
        }
    }

    func testResolveThrowsUnsupportedCipherWithoutPlayerJS() async {
        let resolver = StreamResolver(jsProvider: FailingJSProvider())
        let formats = [
            RawStreamFormat(
                itag: 140,
                url: nil,
                signatureCipher: "s=abc&url=https%3A%2F%2Fexample.com%2Fv",
                mimeType: "audio/mp4",
                bitrate: 130677,
                contentLength: nil,
                isAudioOnly: true
            )
        ]
        let info = PlayerInfo(videoId: "v", title: "t", artist: "a", durationSeconds: nil, formats: formats, playerJSURL: nil)
        do {
            _ = try await resolver.resolve(info)
            XCTFail("expected unsupportedCipher")
        } catch {
            XCTAssertEqual(error as? StreamResolverError, .unsupportedCipher)
        }
    }

    func testResolveThrowsDecipherFailed() async {
        let resolver = StreamResolver(jsProvider: StaticJSProvider(js: "var nothing=function(a){return a};"))
        let formats = [
            RawStreamFormat(
                itag: 140,
                url: nil,
                signatureCipher: "s=abc&url=https%3A%2F%2Fexample.com%2Fv",
                mimeType: "audio/mp4",
                bitrate: 130677,
                contentLength: nil,
                isAudioOnly: true
            )
        ]
        let info = PlayerInfo(
            videoId: "v",
            title: "t",
            artist: "a",
            durationSeconds: nil,
            formats: formats,
            playerJSURL: URL(string: "https://example.com/base.js")
        )
        do {
            _ = try await resolver.resolve(info)
            XCTFail("expected decipherFailed")
        } catch {
            XCTAssertEqual(error as? StreamResolverError, .decipherFailed)
        }
    }
}
