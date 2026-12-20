import AVFoundation
import Foundation
import os

/// Routes AVPlayer's byte-range requests for a googlevideo stream through our own
/// TCP + TLS HTTP/1.1 client (`RangeHTTPClient`).
///
/// googlevideo currently answers HTTP 403 to AVPlayer's own HTTP stack and to
/// URLSession requests that auto-upgrade to HTTP/3/QUIC, while explicit finite
/// `Range: bytes=a-b` requests over HTTP/1.1 get `206 Partial Content`. The delegate
/// rewrites the custom-scheme asset URL back to https and forwards each requested range.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "prismstream"

    private let realURL: URL
    private let queue = DispatchQueue(label: "com.prism.music.ios.stream-loader")
    private let log = Logger(subsystem: "com.prism.music.ios", category: "stream")
    private var fetches: [ObjectIdentifier: FetchCancelToken] = [:]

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
                let requestedEnd = requestedOffset + requestedLength - 1
                end = max(start, requestedEnd)
            } else {
                end = start + 1_048_575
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
        let key = ObjectIdentifier(loadingRequest)
        let token = FetchCancelToken()
        queue.async { [weak self] in
            self?.fetches[key] = token
        }
        log.info("range \(start, privacy: .public)-\(end, privacy: .public) host=\(url.host ?? "-", privacy: .public)")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let outcome: Result<RangeHTTPClient.ParsedResponse, Error>
            do {
                let response = try RangeHTTPClient.fetch(url: url, rangeStart: start, rangeEnd: end)
                outcome = .success(response)
            } catch {
                outcome = .failure(error)
            }
            self.queue.async {
                self.fetches.removeValue(forKey: key)
                guard !loadingRequest.isCancelled, !loadingRequest.isFinished else { return }
                switch outcome {
                case .success(let response):
                    self.log.info("range \(start, privacy: .public)-\(end, privacy: .public) -> HTTP \(response.statusCode, privacy: .public) body=\(response.body.count, privacy: .public) type=\(response.headers["content-type"] ?? "-", privacy: .public)")
                    if let infoRequest {
                        Self.fillContentInformation(infoRequest, response: response)
                    }
                    if let dataRequest {
                        dataRequest.respond(with: response.body)
                    }
                    loadingRequest.finishLoading()
                case .failure(let error):
                    let summary = PlaybackController.errorSummary(error)
                    self.log.error("range fetch failed host=\(url.host ?? "-", privacy: .public): \(summary, privacy: .public)")
                    loadingRequest.finishLoading(with: error)
                }
            }
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        queue.async { [weak self] in
            self?.fetches[key]?.cancel()
            self?.fetches.removeValue(forKey: key)
        }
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
                info.contentType = mime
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

final class FetchCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
