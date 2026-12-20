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

    var errorDescription: String? {
        switch self {
        case .badURL: return "Invalid stream URL"
        case .connectFailed(let reason): return "Could not connect to the stream server (\(reason))"
        case .timedOut: return "The stream server timed out"
        case .sendFailed: return "Could not send the stream request"
        case .invalidResponse: return "The stream server returned an invalid response"
        case .http(let status): return "The stream server returned HTTP \(status)"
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
        timeout: TimeInterval = 25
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
        guard (200..<300).contains(parsed.statusCode) else {
            throw RangeHTTPClientError.http(parsed.statusCode)
        }
        return parsed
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
