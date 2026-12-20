import Foundation
import os

/// Parses the movie duration from an MP4/fMP4 `moov`/`mvhd` box. YouTube audio streams put
/// `moov` near the start of the file, so this works as soon as the first cache chunk arrives.
enum MP4DurationParser {
    static func duration(from data: Data) -> TimeInterval? {
        guard data.count >= 32 else { return nil }
        var offset = 0
        while offset + 8 <= data.count {
            let size = readUInt32(data, offset)
            let type = fourCC(data, offset + 4)
            var boxSize = Int(size)
            var headerSize = 8
            if size == 1 {
                guard offset + 16 <= data.count else { return nil }
                let large = readUInt64(data, offset + 8)
                guard large <= UInt64(Int.max) else { return nil }
                boxSize = Int(large)
                headerSize = 16
            } else if size == 0 {
                boxSize = data.count - offset
            }
            guard boxSize >= headerSize else { return nil }
            if type == "moov" {
                let end = min(offset + boxSize, data.count)
                return mvhdDuration(in: data, start: offset + headerSize, end: end)
            }
            offset += boxSize
        }
        return nil
    }

    private static func mvhdDuration(in data: Data, start: Int, end: Int) -> TimeInterval? {
        var offset = start
        while offset + 8 <= end {
            let size = Int(readUInt32(data, offset))
            let type = fourCC(data, offset + 4)
            if type == "mvhd" {
                let payload = offset + 8
                guard payload + 4 <= end else { return nil }
                let version = data[data.startIndex + payload]
                if version == 0 {
                    guard payload + 20 <= end else { return nil }
                    let timescale = readUInt32(data, payload + 12)
                    let duration = readUInt32(data, payload + 16)
                    guard timescale > 0, duration > 0 else { return nil }
                    return Double(duration) / Double(timescale)
                } else if version == 1 {
                    guard payload + 32 <= end else { return nil }
                    let timescale = readUInt32(data, payload + 20)
                    let duration = readUInt64(data, payload + 24)
                    guard timescale > 0, duration > 0 else { return nil }
                    return Double(duration) / Double(timescale)
                }
                return nil
            }
            guard size >= 8, offset + size <= end else { return nil }
            offset += size
        }
        return nil
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return data[base..<base + 4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private static func readUInt64(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return data[base..<base + 8].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }

    private static func fourCC(_ data: Data, _ offset: Int) -> String {
        guard offset >= 0, offset + 4 <= data.count else { return "" }
        let base = data.startIndex + offset
        return String(bytes: data[base..<base + 4], encoding: .ascii) ?? ""
    }
}

/// Sequentially downloads one resolved googlevideo stream into memory and lets AVPlayer's
/// resource loader read any byte range from the shared cache as it fills. AVPlayer issues and
/// cancels many overlapping range requests; serving them from one cache means a cancelled
/// loading request can never lose bytes or leave a hole in the audio stream.
final class StreamCache: @unchecked Sendable {
    private let url: URL
    private let expectedLength: Int64
    private let onFailure: (@Sendable (Error) -> Void)?
    private let log = Logger(subsystem: "com.prism.music.ios", category: "stream")

    private let condition = NSCondition()
    private var buffer = Data()
    private var completed = false
    private var cancelled = false
    private var failure: Error?
    private var downloadStarted = false
    private var parsedDuration: TimeInterval?
    private var lastDurationParseCount = 0

    init(url: URL, contentLength: Int64?, onFailure: (@Sendable (Error) -> Void)?) {
        self.url = url
        self.expectedLength = contentLength ?? 0
        self.onFailure = onFailure
    }

    var totalLength: Int64? {
        condition.lock()
        defer { condition.unlock() }
        if expectedLength > 0 { return expectedLength }
        return completed ? Int64(buffer.count) : nil
    }

    var error: Error? {
        condition.lock()
        defer { condition.unlock() }
        return failure
    }

    var isComplete: Bool {
        condition.lock()
        defer { condition.unlock() }
        return completed
    }

    var containerDuration: TimeInterval? {
        condition.lock()
        defer { condition.unlock() }
        return parsedDuration
    }

    func start() {
        condition.lock()
        if downloadStarted {
            condition.unlock()
            return
        }
        downloadStarted = true
        condition.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            self.download()
        }
    }

    func cancel() {
        condition.lock()
        cancelled = true
        condition.broadcast()
        condition.unlock()
    }

    /// Waits until bytes at `offset` are available (or the download completes, fails or is
    /// cancelled), then returns up to `maxLength` bytes from `offset`.
    func read(
        offset: Int64,
        maxLength: Int,
        shouldContinue: @escaping @Sendable () -> Bool
    ) -> Data? {
        condition.lock()
        defer { condition.unlock() }
        while true {
            if cancelled || failure != nil { return nil }
            let available = Int64(buffer.count)
            if offset < available {
                let length = Int(min(Int64(maxLength), available - offset))
                let start = buffer.startIndex + Int(offset)
                return buffer.subdata(in: start..<(start + length))
            }
            if completed { return nil }
            if !shouldContinue() { return nil }
            _ = condition.wait(until: Date().addingTimeInterval(0.05))
        }
    }

    private func append(_ data: Data) {
        guard !data.isEmpty else { return }
        condition.lock()
        if cancelled {
            condition.unlock()
            return
        }
        buffer.append(data)
        if parsedDuration == nil, buffer.count >= 512,
           lastDurationParseCount == 0 || buffer.count - lastDurationParseCount >= 32_768 {
            lastDurationParseCount = buffer.count
            if let duration = MP4DurationParser.duration(from: buffer), duration > 0 {
                parsedDuration = duration
                log.info("container duration=\(duration, privacy: .public)")
            }
        }
        condition.broadcast()
        condition.unlock()
    }

    private func finish(error: Error?) {
        condition.lock()
        if let error {
            failure = error
        }
        completed = true
        condition.broadcast()
        condition.unlock()
    }

    private func isCancelled() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        return cancelled
    }

    private func currentCount() -> Int {
        condition.lock()
        defer { condition.unlock() }
        return buffer.count
    }

    private func download() {
        var cursor: Int64 = 0
        var total = expectedLength
        var retries = 0
        while !isCancelled() {
            if total <= 0 {
                do {
                    let probe = try RangeHTTPClient.fetch(url: url, rangeStart: 0, rangeEnd: 1)
                    if let contentRange = probe.headers["content-range"],
                       let slash = contentRange.lastIndex(of: "/"),
                       let value = Int64(contentRange[contentRange.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
                        total = value
                    } else if let lengthText = probe.headers["content-length"], let value = Int64(lengthText), value > 2 {
                        total = value
                    }
                    guard total > 0 else {
                        let error = RangeHTTPClientError.invalidResponse
                        finish(error: error)
                        onFailure?(error)
                        return
                    }
                } catch let error as RangeHTTPClientError {
                    if error == .cancelled || isCancelled() { return }
                    if case .http(let status) = error, status == 403 || status == 410 {
                        finish(error: error)
                        onFailure?(error)
                        return
                    }
                    retries += 1
                    if retries > 3 {
                        finish(error: error)
                        onFailure?(error)
                        return
                    }
                    Thread.sleep(forTimeInterval: 0.15 * Double(retries))
                    continue
                } catch {
                    if isCancelled() { return }
                    retries += 1
                    if retries > 3 {
                        finish(error: error)
                        onFailure?(error)
                        return
                    }
                    Thread.sleep(forTimeInterval: 0.15 * Double(retries))
                    continue
                }
            }

            do {
                let start = cursor
                let end = total - 1
                try RangeHTTPClient.stream(
                    url: url,
                    rangeStart: start,
                    rangeEnd: end,
                    timeout: 30,
                    shouldContinue: { !self.isCancelled() },
                    onResponse: { [weak self] response in
                        self?.log.info("cache HTTP \(response.statusCode, privacy: .public) range \(start, privacy: .public)-\(end, privacy: .public)")
                    },
                    onBody: { [weak self] data in
                        self?.append(data)
                    }
                )
                finish(error: nil)
                return
            } catch let error as RangeHTTPClientError {
                if error == .cancelled || isCancelled() { return }
                let delivered = Int64(currentCount())
                if delivered > cursor { cursor = delivered }
                if cursor >= total {
                    finish(error: nil)
                    return
                }
                if case .http(let status) = error, status == 403 || status == 410 {
                    log.error("cache fetch failed \(cursor, privacy: .public)-\(total - 1, privacy: .public): HTTP \(status, privacy: .public)")
                    finish(error: error)
                    onFailure?(error)
                    return
                }
                retries += 1
                if retries <= 3 {
                    log.info("cache retry \(retries, privacy: .public)/3 at \(cursor, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    Thread.sleep(forTimeInterval: 0.15 * Double(retries))
                    continue
                }
                log.error("cache fetch failed \(cursor, privacy: .public)-\(total - 1, privacy: .public): \(error.localizedDescription, privacy: .public)")
                finish(error: error)
                onFailure?(error)
                return
            } catch {
                if isCancelled() { return }
                let delivered = Int64(currentCount())
                if delivered > cursor { cursor = delivered }
                if cursor >= total {
                    finish(error: nil)
                    return
                }
                retries += 1
                if retries <= 3 {
                    Thread.sleep(forTimeInterval: 0.15 * Double(retries))
                    continue
                }
                finish(error: error)
                onFailure?(error)
                return
            }
        }
    }
}
