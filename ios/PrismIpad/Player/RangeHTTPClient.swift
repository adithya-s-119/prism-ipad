import Foundation
import Network
import Security

enum RangeHTTPClientError: LocalizedError, Equatable {
    case badURL
    case connectFailed(String)
    case timedOut
    case sendFailed
    case invalidResponse
    case http(Int)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .badURL: return "Invalid stream URL"
        case .connectFailed(let reason): return "Could not connect to the stream server (\(reason))"
        case .timedOut: return "The stream server timed out"
        case .sendFailed: return "Could not send the stream request"
        case .invalidResponse: return "The stream server returned an invalid response"
        case .http(let status): return "The stream server returned HTTP \(status)"
        case .cancelled: return "The stream request was cancelled"
        }
    }
}

/// Minimal HTTPS client for media byte ranges over TCP + TLS with HTTP/1.1.
///
/// Foundation's URLSession (and AVPlayer's own HTTP stack) auto-upgrades to HTTP/3/QUIC
/// for googlevideo, and that path currently answers 403. This client talks TCP + TLS with
/// ALPN `http/1.1` and an explicit finite `Range` header, which googlevideo answers with
/// `206 Partial Content`.
enum RangeHTTPClient {
    struct ParsedResponse: Sendable {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    private static let userAgent = "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/604.1"

    static func fetch(
        url: URL,
        rangeStart: Int64,
        rangeEnd: Int64,
        timeout: TimeInterval = 25,
        redirects: Int = 0
    ) throws -> ParsedResponse {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host, !host.isEmpty else {
            throw RangeHTTPClientError.badURL
        }
        let portNumber = UInt16(components.port ?? 443)
        let endpointPort: NWEndpoint.Port = NWEndpoint.Port(rawValue: portNumber) ?? 443

        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, host)
        sec_protocol_options_add_tls_application_protocol(tlsOptions.securityProtocolOptions, "http/1.1")
        let parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        parameters.serviceClass = .responsiveData

        let queue = DispatchQueue(label: "com.prism.music.ios.range-http")
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: parameters)

        let state = ConnectState()
        let readySemaphore = DispatchSemaphore(value: 0)
        connection.stateUpdateHandler = { newState in
            switch newState {
            case .ready:
                if state.markReady() { readySemaphore.signal() }
            case .failed(let error):
                if state.markFailed(error.localizedDescription) { readySemaphore.signal() }
            case .cancelled:
                if state.markFailed("Connection cancelled") { readySemaphore.signal() }
            default:
                break
            }
        }
        connection.start(queue: queue)

        guard readySemaphore.wait(timeout: .now() + timeout) == .success else {
            connection.cancel()
            throw RangeHTTPClientError.timedOut
        }
        let snapshot = state.snapshot()
        guard snapshot.ready else {
            connection.cancel()
            throw RangeHTTPClientError.connectFailed(snapshot.failure ?? "connection failed")
        }

        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
        let requestText =
            "GET \(path)\(query) HTTP/1.1\r\n" +
            "Host: \(host)\r\n" +
            "Range: bytes=\(rangeStart)-\(rangeEnd)\r\n" +
            "User-Agent: \(userAgent)\r\n" +
            "Accept: */*\r\n" +
            "Accept-Encoding: identity\r\n" +
            "Connection: close\r\n\r\n"

        let sendSemaphore = DispatchSemaphore(value: 0)
        let sendResult = SendResult()
        connection.send(content: Data(requestText.utf8), completion: .contentProcessed { error in
            sendResult.ok = (error == nil)
            sendSemaphore.signal()
        })
        guard sendSemaphore.wait(timeout: .now() + timeout) == .success else {
            connection.cancel()
            throw RangeHTTPClientError.timedOut
        }
        guard sendResult.ok else {
            connection.cancel()
            throw RangeHTTPClientError.sendFailed
        }

        let doneSemaphore = DispatchSemaphore(value: 0)
        let receiveState = ReceiveState()
        func finish(_ errorText: String?) {
            if receiveState.finish(errorText: errorText) {
                doneSemaphore.signal()
            }
        }
        func receiveNext() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 512 * 1024) { data, _, isComplete, error in
                if let data {
                    receiveState.append(data)
                }
                if let error {
                    finish(error.localizedDescription)
                    return
                }
                if isComplete {
                    finish(nil)
                    return
                }
                if let parsed = self.parse(receiveState.buffer),
                   let lengthText = parsed.headers["content-length"],
                   let expected = Int(lengthText),
                   parsed.body.count >= expected {
                    finish(nil)
                    return
                }
                receiveNext()
            }
        }
        receiveNext()

        guard doneSemaphore.wait(timeout: .now() + timeout) == .success else {
            connection.cancel()
            throw RangeHTTPClientError.timedOut
        }
        connection.cancel()

        let buffer = receiveState.snapshotBuffer()
        if let errorText = receiveState.snapshotError(), buffer.isEmpty {
            throw RangeHTTPClientError.connectFailed(errorText)
        }
        guard let parsed = parse(buffer) else {
            throw RangeHTTPClientError.invalidResponse
        }
        if (300..<400).contains(parsed.statusCode),
           redirects < 4,
           let location = parsed.headers["location"],
           let nextURL = URL(string: location, relativeTo: url)?.absoluteURL {
            return try fetch(
                url: nextURL,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                timeout: timeout,
                redirects: redirects + 1
            )
        }
        guard (200..<300).contains(parsed.statusCode) else {
            throw RangeHTTPClientError.http(parsed.statusCode)
        }
        return parsed
    }

    /// Streams a byte-range response over HTTP/1.1 TCP+TLS: `onResponse` is called once the
    /// status line and headers are parsed, then `onBody` is called for every received data
    /// chunk as it arrives (instead of waiting for the whole range). Returning false from
    /// `shouldContinue` cancels the transfer (`.cancelled`).
    static func stream(
        url: URL,
        rangeStart: Int64,
        rangeEnd: Int64,
        timeout: TimeInterval = 25,
        redirects: Int = 0,
        shouldContinue: @escaping @Sendable () -> Bool,
        onResponse: @escaping @Sendable (ParsedResponse) -> Void,
        onBody: @escaping @Sendable (Data) -> Void
    ) throws {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host, !host.isEmpty else {
            throw RangeHTTPClientError.badURL
        }
        if !shouldContinue() {
            throw RangeHTTPClientError.cancelled
        }
        let portNumber = UInt16(components.port ?? 443)
        let endpointPort: NWEndpoint.Port = NWEndpoint.Port(rawValue: portNumber) ?? 443

        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, host)
        sec_protocol_options_add_tls_application_protocol(tlsOptions.securityProtocolOptions, "http/1.1")
        let parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        parameters.serviceClass = .responsiveData

        let queue = DispatchQueue(label: "com.prism.music.ios.range-http-stream")
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: parameters)

        let state = ConnectState()
        let readySemaphore = DispatchSemaphore(value: 0)
        connection.stateUpdateHandler = { newState in
            switch newState {
            case .ready:
                if state.markReady() { readySemaphore.signal() }
            case .failed(let error):
                if state.markFailed(error.localizedDescription) { readySemaphore.signal() }
            case .cancelled:
                if state.markFailed("Connection cancelled") { readySemaphore.signal() }
            default:
                break
            }
        }
        connection.start(queue: queue)

        guard readySemaphore.wait(timeout: .now() + timeout) == .success else {
            connection.cancel()
            throw RangeHTTPClientError.timedOut
        }
        let snapshot = state.snapshot()
        guard snapshot.ready else {
            connection.cancel()
            throw RangeHTTPClientError.connectFailed(snapshot.failure ?? "connection failed")
        }

        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
        let requestText =
            "GET \(path)\(query) HTTP/1.1\r\n" +
            "Host: \(host)\r\n" +
            "Range: bytes=\(rangeStart)-\(rangeEnd)\r\n" +
            "User-Agent: \(userAgent)\r\n" +
            "Accept: */*\r\n" +
            "Accept-Encoding: identity\r\n" +
            "Connection: close\r\n\r\n"

        let sendSemaphore = DispatchSemaphore(value: 0)
        let sendResult = SendResult()
        connection.send(content: Data(requestText.utf8), completion: .contentProcessed { error in
            sendResult.ok = (error == nil)
            sendSemaphore.signal()
        })
        guard sendSemaphore.wait(timeout: .now() + timeout) == .success else {
            connection.cancel()
            throw RangeHTTPClientError.timedOut
        }
        guard sendResult.ok else {
            connection.cancel()
            throw RangeHTTPClientError.sendFailed
        }

        let doneSemaphore = DispatchSemaphore(value: 0)
        let separator = Data("\r\n\r\n".utf8)
        var buffer = Data()
        var headerParsed = false
        var expectedBodyLength: Int?
        var forwarded = 0
        var done = false
        var finalError: RangeHTTPClientError?
        var redirectURL: URL?

        func finish(_ error: RangeHTTPClientError?) {
            guard !done else { return }
            done = true
            finalError = error
            doneSemaphore.signal()
        }

        func processBuffer() {
            guard !done else { return }
            if !headerParsed {
                guard let headerRange = buffer.range(of: separator) else { return }
                let headerData = buffer.subdata(in: buffer.startIndex..<headerRange.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<headerRange.upperBound)
                guard let headerText = String(data: headerData, encoding: .isoLatin1) else {
                    finish(.invalidResponse)
                    return
                }
                var lines = headerText.components(separatedBy: "\r\n")
                guard let statusLine = lines.first else {
                    finish(.invalidResponse)
                    return
                }
                let statusParts = statusLine.split(separator: " ", maxSplits: 2)
                guard statusParts.count >= 2, let status = Int(statusParts[1]) else {
                    finish(.invalidResponse)
                    return
                }
                lines.removeFirst()
                var headers: [String: String] = [:]
                for line in lines {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[name] = value
                }
                if let lengthText = headers["content-length"], let length = Int(lengthText) {
                    expectedBodyLength = length
                }
                headerParsed = true
                if (300..<400).contains(status) {
                    if redirects < 4,
                       let location = headers["location"],
                       let resolved = URL(string: location, relativeTo: url)?.absoluteURL {
                        redirectURL = resolved
                        finish(nil)
                        return
                    }
                    finish(.http(status))
                    return
                }
                guard (200..<300).contains(status) else {
                    finish(.http(status))
                    return
                }
                if rangeStart > 0, status == 200 {
                    finish(.invalidResponse)
                    return
                }
                if let contentRange = headers["content-range"] {
                    let lower = contentRange.lowercased()
                    if lower.hasPrefix("bytes ") {
                        let spec = contentRange.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        if let dash = spec.firstIndex(of: "-"),
                           let value = Int64(spec[..<dash].trimmingCharacters(in: .whitespaces)),
                           value != rangeStart {
                            finish(.invalidResponse)
                            return
                        }
                    }
                }
                onResponse(ParsedResponse(statusCode: status, headers: headers, body: Data()))
            }
            guard !done else { return }
            if let expectedBodyLength {
                let remaining = expectedBodyLength - forwarded
                if remaining <= 0 {
                    finish(nil)
                    return
                }
                if buffer.count > remaining {
                    buffer = Data(buffer.prefix(remaining))
                }
            }
            if !buffer.isEmpty {
                if !shouldContinue() {
                    finish(.cancelled)
                    return
                }
                let chunk = buffer
                buffer.removeAll(keepingCapacity: true)
                forwarded += chunk.count
                onBody(chunk)
                if let expectedBodyLength, forwarded >= expectedBodyLength {
                    finish(nil)
                }
            }
        }

        func receiveNext() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    buffer.append(data)
                    processBuffer()
                }
                if done { return }
                if let error {
                    finish(.connectFailed(error.localizedDescription))
                    return
                }
                if isComplete {
                    if !headerParsed {
                        finish(.invalidResponse)
                    } else if let expectedBodyLength, forwarded < expectedBodyLength {
                        finish(.invalidResponse)
                    } else {
                        finish(nil)
                    }
                    return
                }
                if !shouldContinue() {
                    finish(.cancelled)
                    return
                }
                receiveNext()
            }
        }
        receiveNext()

        if doneSemaphore.wait(timeout: .now() + timeout) == .success {
            connection.cancel()
            if let finalError {
                throw finalError
            }
            if let redirectURL {
                try stream(
                    url: redirectURL,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd,
                    timeout: timeout,
                    redirects: redirects + 1,
                    shouldContinue: shouldContinue,
                    onResponse: onResponse,
                    onBody: onBody
                )
                return
            }
            return
        }
        connection.cancel()
        throw RangeHTTPClientError.timedOut
    }

    static func parse(_ data: Data) -> ParsedResponse? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerRange = data.range(of: separator) else { return nil }
        let headerData = data.subdata(in: data.startIndex..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .isoLatin1) else { return nil }
        var lines = headerText.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else { return nil }
        let statusParts = statusLine.split(separator: " ", maxSplits: 2)
        guard statusParts.count >= 2, let status = Int(statusParts[1]) else { return nil }
        lines.removeFirst()
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        let body = data.subdata(in: headerRange.upperBound..<data.endIndex)
        return ParsedResponse(statusCode: status, headers: headers, body: body)
    }
}

private final class ConnectState: @unchecked Sendable {
    private let lock = NSLock()
    private var ready = false
    private var failure: String?

    func markReady() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if ready { return false }
        ready = true
        return true
    }

    func markFailed(_ text: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if ready { return false }
        failure = text
        return true
    }

    func snapshot() -> (ready: Bool, failure: String?) {
        lock.lock()
        defer { lock.unlock() }
        return (ready, failure)
    }
}

private final class SendResult: @unchecked Sendable {
    var ok = false
}

private final class ReceiveState: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    private var errorText: String?
    private var finished = false

    var buffer: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ data: Data) {
        lock.lock()
        storage.append(data)
        lock.unlock()
    }

    func finish(errorText: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        finished = true
        self.errorText = errorText
        return true
    }

    func snapshotBuffer() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func snapshotError() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return errorText
    }
}
