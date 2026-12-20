import AVFoundation
import Foundation
import os
import UniformTypeIdentifiers

/// Routes AVPlayer's byte-range requests for a googlevideo stream through our own
/// TCP + TLS HTTP/1.1 client (`RangeHTTPClient`).
///
/// googlevideo answers HTTP 403 to AVPlayer's own HTTP stack and to URLSession requests
/// that auto-upgrade to HTTP/3/QUIC, while explicit finite `Range: bytes=a-b` requests
/// over HTTP/1.1 get `206 Partial Content`. Large requests are fetched in <= 1 MiB
/// chunks so they stay within googlevideo's per-request range limits, and the body of
/// each range is forwarded to AVPlayer as it arrives so playback can start on the first
/// bytes instead of waiting for the whole range.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "prismstream"
    static let maxChunkBytes: Int64 = 1_048_576

    private let realURL: URL
    private let knownContentType: String?
    private let knownContentLength: Int64?
    private let onFailure: (@Sendable (Error) -> Void)?
    private let log = Logger(subsystem: "com.prism.music.ios", category: "stream")

    init(
        realURL: URL,
        mimeType: String? = nil,
        contentLength: Int64? = nil,
        onFailure: (@Sendable (Error) -> Void)? = nil
    ) {
        self.realURL = realURL
        self.knownContentType = Self.contentTypeUTI(for: mimeType)
        self.knownContentLength = contentLength.flatMap { $0 > 0 ? $0 : nil }
        self.onFailure = onFailure
        super.init()
    }

    /// The asset URL to hand to AVURLAsset; keeps host, path and query but uses a custom
    /// scheme so AVFoundation consults the resource loader delegate.
    static func proxyURL(for realURL: URL) -> URL? {
        guard var components = URLComponents(url: realURL, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = scheme
        return components.url
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let dataRequest = loadingRequest.dataRequest
        let infoRequest = loadingRequest.contentInformationRequest
        let infoFilled = infoRequest.map { fillKnownContentInformation($0) } ?? false

        let start: Int64
        var end: Int64
        if let dataRequest {
            let requestedOffset = dataRequest.requestedOffset
            let offset = dataRequest.currentOffset > 0 ? dataRequest.currentOffset : requestedOffset
            start = max(0, offset)
            let requestedLength = Int64(dataRequest.requestedLength)
            if requestedLength > 0 {
                end = max(start, requestedOffset + requestedLength - 1)
            } else {
                end = start + Self.maxChunkBytes - 1
            }
            if let total = knownContentLength {
                if start >= total {
                    loadingRequest.finishLoading()
                    return true
                }
                end = min(end, total - 1)
            }
            if end < start {
                loadingRequest.finishLoading()
                return true
            }
        } else if infoRequest != nil {
            if infoFilled {
                loadingRequest.finishLoading()
                return true
            }
            // Unknown metadata: a 2-byte probe yields Content-Range with the total size.
            start = 0
            end = 1
        } else {
            loadingRequest.finishLoading(
                with: NSError(
                    domain: "PrismStream",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "Unsupported resource loading request"]
                )
            )
            return false
        }

        let url = realURL
        let isInfoOnly = dataRequest == nil
        log.info("range \(start, privacy: .public)-\(end, privacy: .public) infoOnly=\(isInfoOnly ? "yes" : "no", privacy: .public) known=\(self.knownContentLength != nil ? "yes" : "no", privacy: .public) host=\(url.host ?? "-", privacy: .public)")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            if let dataRequest {
                self.streamDataRequest(
                    loadingRequest: loadingRequest,
                    dataRequest: dataRequest,
                    infoRequest: infoRequest,
                    infoFilled: infoFilled,
                    url: url,
                    start: start,
                    end: end
                )
            } else if let infoRequest {
                self.probeContentInformation(
                    loadingRequest: loadingRequest,
                    infoRequest: infoRequest,
                    url: url,
                    start: start,
                    end: end
                )
            }
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        log.info("loading request cancelled")
    }

    // MARK: - Streaming

    private final class LoadState: @unchecked Sendable {
        var infoFilled: Bool
        var loggedFirstResponse = false
        var loggedFirstBytes = false
        var totalBytes = 0
        var attemptBytes = 0

        init(infoFilled: Bool) {
            self.infoFilled = infoFilled
        }
    }

    private func streamDataRequest(
        loadingRequest: AVAssetResourceLoadingRequest,
        dataRequest: AVAssetResourceLoadingDataRequest,
        infoRequest: AVAssetResourceLoadingContentInformationRequest?,
        infoFilled: Bool,
        url: URL,
        start: Int64,
        end: Int64
    ) {
        let state = LoadState(infoFilled: infoFilled)
        var cursor = start
        var chunks = 0
        while cursor <= end {
            if loadingRequest.isCancelled || loadingRequest.isFinished { return }
            let chunkEnd = min(cursor + Self.maxChunkBytes - 1, end)
            var attempt = 0
            while true {
                state.attemptBytes = 0
                do {
                    try RangeHTTPClient.stream(
                        url: url,
                        rangeStart: cursor,
                        rangeEnd: chunkEnd,
                        shouldContinue: { !loadingRequest.isCancelled && !loadingRequest.isFinished },
                        onResponse: { [weak self] response in
                            guard !state.loggedFirstResponse else { return }
                            state.loggedFirstResponse = true
                            if !state.infoFilled, let infoRequest {
                                Self.fillContentInformation(infoRequest, response: response)
                                state.infoFilled = true
                            }
                            self?.log.info("range \(start, privacy: .public)-\(end, privacy: .public) HTTP \(response.statusCode, privacy: .public) type=\(response.headers["content-type"] ?? "-", privacy: .public) streaming")
                        },
                        onBody: { [weak self] data in
                            if !state.loggedFirstBytes {
                                state.loggedFirstBytes = true
                                self?.log.info("range \(start, privacy: .public)-\(end, privacy: .public) first bytes=\(data.count, privacy: .public)")
                            }
                            state.attemptBytes += data.count
                            state.totalBytes += data.count
                            dataRequest.respond(with: data)
                        }
                    )
                    chunks += 1
                    cursor = chunkEnd + 1
                    break
                } catch let error as RangeHTTPClientError {
                    if error == .cancelled { return }
                    // A capped guest session refuses ranges past ~1 MiB on every retry; let the
                    // controller refresh the guest identity and re-resolve instead of hammering
                    // this URL again.
                    let isRefusal: Bool
                    if case .http(let status) = error {
                        isRefusal = status == 403 || status == 410
                    } else {
                        isRefusal = false
                    }
                    if !isRefusal, attempt < 3, state.attemptBytes == 0,
                       !loadingRequest.isCancelled, !loadingRequest.isFinished {
                        // Retry on fresh connections with a little backoff: googlevideo can refuse a
                        // range on one edge/request and serve the same range fine on the next.
                        attempt += 1
                        log.info("range retry \(attempt, privacy: .public)/3 \(cursor, privacy: .public)-\(chunkEnd, privacy: .public) status=\(error.localizedDescription, privacy: .public)")
                        Thread.sleep(forTimeInterval: 0.15 * Double(attempt))
                        continue
                    }
                    logFetchFailure(error, cursor: cursor, chunkEnd: chunkEnd, url: url, loadingRequest: loadingRequest)
                    onFailure?(error)
                    return
                } catch {
                    if attempt < 3, state.attemptBytes == 0,
                       !loadingRequest.isCancelled, !loadingRequest.isFinished {
                        attempt += 1
                        Thread.sleep(forTimeInterval: 0.15 * Double(attempt))
                        continue
                    }
                    logFetchFailure(error, cursor: cursor, chunkEnd: chunkEnd, url: url, loadingRequest: loadingRequest)
                    onFailure?(error)
                    return
                }
            }
        }
        if !loadingRequest.isCancelled, !loadingRequest.isFinished {
            loadingRequest.finishLoading()
        }
        log.info("range \(start, privacy: .public)-\(end, privacy: .public) complete chunks=\(chunks, privacy: .public) bytes=\(state.totalBytes, privacy: .public)")
    }

    private func probeContentInformation(
        loadingRequest: AVAssetResourceLoadingRequest,
        infoRequest: AVAssetResourceLoadingContentInformationRequest,
        url: URL,
        start: Int64,
        end: Int64
    ) {
        do {
            let response = try RangeHTTPClient.fetch(url: url, rangeStart: start, rangeEnd: end)
            Self.fillContentInformation(infoRequest, response: response)
            log.info("range \(start, privacy: .public)-\(end, privacy: .public) infoOnly probe HTTP \(response.statusCode, privacy: .public) type=\(response.headers["content-type"] ?? "-", privacy: .public)")
            if !loadingRequest.isCancelled, !loadingRequest.isFinished {
                loadingRequest.finishLoading()
            }
        } catch {
            logFetchFailure(error, cursor: start, chunkEnd: end, url: url, loadingRequest: loadingRequest)
            onFailure?(error)
        }
    }

    private func logFetchFailure(
        _ error: Error,
        cursor: Int64,
        chunkEnd: Int64,
        url: URL,
        loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let summary = PlaybackController.errorSummary(error)
        log.error("range fetch failed \(cursor, privacy: .public)-\(chunkEnd, privacy: .public) host=\(url.host ?? "-", privacy: .public): \(summary, privacy: .public)")
        if !loadingRequest.isCancelled, !loadingRequest.isFinished {
            loadingRequest.finishLoading(with: error)
        }
    }

    // MARK: - Helpers

    private func fillKnownContentInformation(_ info: AVAssetResourceLoadingContentInformationRequest) -> Bool {
        guard let knownContentType, let knownContentLength else { return false }
        info.contentType = knownContentType
        info.contentLength = knownContentLength
        info.isByteRangeAccessSupported = true
        return true
    }

    private static func contentTypeUTI(for mimeType: String?) -> String? {
        guard let mimeType else { return nil }
        let base = mimeType
            .components(separatedBy: ";")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !base.isEmpty else { return nil }
        return UTType(mimeType: base)?.identifier ?? base
    }

    private static func fillContentInformation(
        _ info: AVAssetResourceLoadingContentInformationRequest,
        response: RangeHTTPClient.ParsedResponse
    ) {
        if let contentType = response.headers["content-type"] {
            let mime = contentType
                .components(separatedBy: ";")
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let mime, !mime.isEmpty {
                // CoreMedia expects a UTI here (e.g. "public.mp4" / "public.mpeg-4-audio"),
                // not a raw MIME type; convert the server's Content-Type through UTType.
                if let uti = UTType(mimeType: mime)?.identifier {
                    info.contentType = uti
                } else {
                    info.contentType = mime
                }
            }
        }
        if let total = totalLength(from: response) {
            info.contentLength = total
        }
        let acceptsBytes = response.headers["accept-ranges"]?.lowercased().contains("bytes") ?? false
        info.isByteRangeAccessSupported = response.statusCode == 206 || acceptsBytes
    }

    private static func totalLength(from response: RangeHTTPClient.ParsedResponse) -> Int64? {
        if let contentRange = response.headers["content-range"],
           let slash = contentRange.lastIndex(of: "/") {
            let total = contentRange[contentRange.index(after: slash)...].trimmingCharacters(in: .whitespaces)
            if let value = Int64(total) {
                return value
            }
        }
        if let length = response.headers["content-length"], let value = Int64(length) {
            return value
        }
        return nil
    }
}
