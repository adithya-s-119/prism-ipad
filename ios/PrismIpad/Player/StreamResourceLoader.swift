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
/// chunks so they stay within googlevideo's per-request range limits.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "prismstream"
    static let maxChunkBytes: Int64 = 1_048_576

    private let realURL: URL
    private let log = Logger(subsystem: "com.prism.music.ios", category: "stream")

    init(realURL: URL) {
        self.realURL = realURL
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

        let start: Int64
        let end: Int64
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
        } else if infoRequest != nil {
            // Content-information-only request: a 2-byte probe yields Content-Range with total size.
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
        log.info("range \(start, privacy: .public)-\(end, privacy: .public) infoOnly=\(isInfoOnly ? "yes" : "no", privacy: .public) host=\(url.host ?? "-", privacy: .public)")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var cursor = start
            var firstChunk = true
            var chunks = 0
            while cursor <= end {
                if loadingRequest.isCancelled || loadingRequest.isFinished {
                    return
                }
                let chunkEnd = min(cursor + Self.maxChunkBytes - 1, end)
                do {
                    let response = try RangeHTTPClient.fetch(url: url, rangeStart: cursor, rangeEnd: chunkEnd)
                    chunks += 1
                    if firstChunk {
                        if let infoRequest {
                            Self.fillContentInformation(infoRequest, response: response)
                        }
                        firstChunk = false
                        self?.log.info("range \(start, privacy: .public)-\(end, privacy: .public) first chunk HTTP \(response.statusCode, privacy: .public) type=\(response.headers["content-type"] ?? "-", privacy: .public) bytes=\(response.body.count, privacy: .public)")
                    }
                    if let dataRequest, !response.body.isEmpty {
                        dataRequest.respond(with: response.body)
                    }
                    cursor = chunkEnd + 1
                } catch {
                    let summary = PlaybackController.errorSummary(error)
                    self?.log.error("range fetch failed \(cursor, privacy: .public)-\(chunkEnd, privacy: .public) host=\(url.host ?? "-", privacy: .public): \(summary, privacy: .public)")
                    if !loadingRequest.isCancelled, !loadingRequest.isFinished {
                        loadingRequest.finishLoading(with: error)
                    }
                    return
                }
            }
            if !loadingRequest.isCancelled, !loadingRequest.isFinished {
                loadingRequest.finishLoading()
            }
            self?.log.info("range \(start, privacy: .public)-\(end, privacy: .public) complete chunks=\(chunks, privacy: .public)")
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        log.info("loading request cancelled")
    }

    // MARK: - Helpers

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
