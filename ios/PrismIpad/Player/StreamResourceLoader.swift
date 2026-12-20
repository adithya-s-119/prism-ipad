import AVFoundation
import Foundation
import os
import UniformTypeIdentifiers

/// Routes AVPlayer's byte-range requests for a googlevideo stream to a shared sequential
/// `StreamCache`. AVPlayer creates, cancels and re-issues many range requests; serving them
/// from one cache keeps the audio contiguous (a cancelled request can never leave a hole)
/// and avoids refetching the same bytes over the network.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "prismstream"

    private let realURL: URL
    private let knownContentType: String?
    private let knownContentLength: Int64?
    private let cache: StreamCache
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
        self.cache = StreamCache(url: realURL, contentLength: contentLength, onFailure: onFailure)
        super.init()
        cache.start()
    }

    deinit {
        cache.cancel()
    }

    /// True media duration parsed from the MP4 `mvhd` box once the first bytes arrive.
    var parsedDuration: TimeInterval? {
        cache.containerDuration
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

        if let dataRequest {
            let requestedOffset = dataRequest.requestedOffset
            let offset = dataRequest.currentOffset > 0 ? dataRequest.currentOffset : requestedOffset
            let start = max(0, offset)
            let requestedLength = Int64(dataRequest.requestedLength)
            var end: Int64
            if requestedLength > 0 {
                end = max(start, requestedOffset + requestedLength - 1)
            } else {
                end = start + 1_048_576 - 1
            }
            if let total = knownContentLength ?? cache.totalLength {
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
            log.info("range \(start, privacy: .public)-\(end, privacy: .public) host=\(self.realURL.host ?? "-", privacy: .public)")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.serveDataRequest(loadingRequest: loadingRequest, dataRequest: dataRequest, start: start, end: end)
            }
            return true
        }

        if let infoRequest {
            if infoFilled {
                loadingRequest.finishLoading()
                return true
            }
            // Unknown metadata: a 2-byte probe yields Content-Range with the total size.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                do {
                    let response = try RangeHTTPClient.fetch(url: self.realURL, rangeStart: 0, rangeEnd: 1)
                    Self.fillContentInformation(infoRequest, response: response)
                    self.log.info("range 0-1 infoOnly probe HTTP \(response.statusCode, privacy: .public)")
                    if !loadingRequest.isCancelled, !loadingRequest.isFinished {
                        loadingRequest.finishLoading()
                    }
                } catch {
                    self.logFetchFailure(error, cursor: 0, chunkEnd: 1, loadingRequest: loadingRequest)
                }
            }
            return true
        }

        loadingRequest.finishLoading(
            with: NSError(
                domain: "PrismStream",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unsupported resource loading request"]
            )
        )
        return false
    }

    private func serveDataRequest(
        loadingRequest: AVAssetResourceLoadingRequest,
        dataRequest: AVAssetResourceLoadingDataRequest,
        start: Int64,
        end: Int64
    ) {
        var cursor = start
        var loggedFirst = false
        while cursor <= end {
            if loadingRequest.isCancelled || loadingRequest.isFinished { return }
            let maxLength = Int(min(end - cursor + 1, 256 * 1024))
            guard let chunk = cache.read(
                offset: cursor,
                maxLength: maxLength,
                shouldContinue: { !loadingRequest.isCancelled && !loadingRequest.isFinished }
            ) else {
                if loadingRequest.isCancelled || loadingRequest.isFinished { return }
                if let error = cache.error {
                    logFetchFailure(error, cursor: cursor, chunkEnd: end, loadingRequest: loadingRequest)
                } else if !loadingRequest.isCancelled, !loadingRequest.isFinished {
                    loadingRequest.finishLoading()
                }
                return
            }
            if !loggedFirst {
                loggedFirst = true
                log.info("range \(start, privacy: .public)-\(end, privacy: .public) first bytes=\(chunk.count, privacy: .public)")
            }
            guard !loadingRequest.isCancelled, !loadingRequest.isFinished else { return }
            dataRequest.respond(with: chunk)
            cursor += Int64(chunk.count)
        }
        if !loadingRequest.isCancelled, !loadingRequest.isFinished {
            loadingRequest.finishLoading()
        }
        log.info("range \(start, privacy: .public)-\(end, privacy: .public) complete bytes=\(cursor - start, privacy: .public)")
    }

    private func logFetchFailure(
        _ error: Error,
        cursor: Int64,
        chunkEnd: Int64,
        loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let summary = PlaybackController.errorSummary(error)
        log.error("range fetch failed \(cursor, privacy: .public)-\(chunkEnd, privacy: .public) host=\(self.realURL.host ?? "-", privacy: .public): \(summary, privacy: .public)")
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
