import AVFoundation
import Foundation

/// Routes AVPlayer's byte-range requests for a googlevideo stream through URLSession.
///
/// AVPlayer/CoreMedia's own HTTP stack gets HTTP 403 from googlevideo (surfaced as
/// CoreMediaErrorDomain -12660) because googlevideo currently rejects range-less and
/// open-ended requests. URLSession requests with an explicit finite `Range: bytes=a-b`
/// header get `206 Partial Content`, so this delegate rewrites the custom-scheme asset
/// URL back to https and forwards each finite byte range.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "prismstream"

    private static let userAgent = "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/604.1"

    private let realURL: URL
    private let session: URLSession
    private let queue = DispatchQueue(label: "com.prism.music.ios.stream-loader")
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]

    init(realURL: URL, session: URLSession = .shared) {
        self.realURL = realURL
        self.session = session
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

        var request = URLRequest(url: realURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        let key = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard !loadingRequest.isCancelled, !loadingRequest.isFinished else { return }
            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                loadingRequest.finishLoading(
                    with: NSError(
                        domain: "PrismStream",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "Stream server returned no HTTP response"]
                    )
                )
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                loadingRequest.finishLoading(
                    with: NSError(
                        domain: "PrismStream",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "Stream server returned HTTP \(http.statusCode)"]
                    )
                )
                return
            }
            if let infoRequest {
                Self.fillContentInformation(infoRequest, response: http)
            }
            if let dataRequest, let data {
                dataRequest.respond(with: data)
            }
            loadingRequest.finishLoading()
        }
        queue.async { [weak self] in
            self?.tasks[key] = task
        }
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        queue.async { [weak self] in
            guard let self else { return }
            self.tasks[key]?.cancel()
            self.tasks.removeValue(forKey: key)
        }
    }

    // MARK: - Helpers

    private static func fillContentInformation(
        _ info: AVAssetResourceLoadingContentInformationRequest,
        response: HTTPURLResponse
    ) {
        if let contentType = response.value(forHTTPHeaderField: "Content-Type") {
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
        let acceptsBytes = response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") ?? false
        info.isByteRangeAccessSupported = response.statusCode == 206 || acceptsBytes
    }

    private static func totalLength(from response: HTTPURLResponse) -> Int64? {
        if let contentRange = response.value(forHTTPHeaderField: "Content-Range"),
           let slash = contentRange.lastIndex(of: "/") {
            let total = contentRange[contentRange.index(after: slash)...].trimmingCharacters(in: .whitespaces)
            if let value = Int64(total) {
                return value
            }
        }
        if let length = response.value(forHTTPHeaderField: "Content-Length"), let value = Int64(length) {
            return value
        }
        return nil
    }
}
