import Accelerate
import AudioToolbox
import AVFoundation
import CoreMedia
import Darwin
import Foundation
import os
import PrismKit

/// Result of running Spleeter's two ONNX networks on one chunk.
struct SpleeterError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Loads Prism's Spleeter 2-stem ONNX models (vocals + accompaniment) through ONNX Runtime and
/// produces the soft vocal mask for a chunk of magnitude spectra.
final class SpleeterEngine {
    static let shared = SpleeterEngine()

    private let lock = NSLock()
    private var handle: OpaquePointer?
    private var loadError: String?

    private init() {}

    private func ensureLoaded() throws -> OpaquePointer {
        if let handle { return handle }
        if let loadError { throw SpleeterError(message: loadError) }
        guard let vocalsURL = Self.modelURL("vocals.fp16"),
              let accompanimentURL = Self.modelURL("accompaniment.fp16") else {
            loadError = "Spleeter model files are missing from the app bundle"
            throw SpleeterError(message: loadError!)
        }
        var errorPointer: UnsafeMutablePointer<CChar>?
        let created = vocalsURL.path.withCString { vocalsPath in
            accompanimentURL.path.withCString { accompanimentPath in
                prism_spleeter_create(vocalsPath, accompanimentPath, &errorPointer)
            }
        }
        guard let created else {
            let message = Self.takeError(errorPointer) ?? "Couldn't load the Spleeter models"
            loadError = message
            throw SpleeterError(message: message)
        }
        handle = created
        return created
    }

    private static func modelURL(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "onnx")
            ?? Bundle.main.url(forResource: name, withExtension: "onnx", subdirectory: "Models")
    }

    private static func takeError(_ pointer: UnsafeMutablePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        defer { prism_spleeter_free_error(pointer) }
        return String(cString: UnsafePointer(pointer))
    }

    /// `input` is the magnitude tensor [2, 1, 512, 1024] flattened (2 * 512 * 1024 floats).
    /// Returns the soft vocal mask with the same layout.
    func mask(input: [Float]) throws -> [Float] {
        let count = 2 * 512 * 1024
        guard input.count == count else {
            throw SpleeterError(message: "Unexpected Spleeter input size")
        }
        lock.lock()
        defer { lock.unlock() }
        let session = try ensureLoaded()
        var output = [Float](repeating: 0, count: count)
        var errorPointer: UnsafeMutablePointer<CChar>?
        let status: Int32 = input.withUnsafeBufferPointer { inputPointer -> Int32 in
            output.withUnsafeMutableBufferPointer { outputPointer -> Int32 in
                guard let inputBase = inputPointer.baseAddress, let outputBase = outputPointer.baseAddress else { return -1 }
                return prism_spleeter_run(session, inputBase, outputBase, &errorPointer)
            }
        }
        guard status == 0 else {
            throw SpleeterError(message: Self.takeError(errorPointer) ?? "Spleeter inference failed")
        }
        return output
    }
}

/// Real FFT of 4096 samples (periodic Hann, 75% overlap) using Accelerate's vDSP packed real FFT.
/// Forward returns true DFT bins 0...2048; inverse takes masked true DFT bins and writes a
/// windowed 4096-sample frame.
final class SpleeterFFT {
    static let n = 4096
    static let half = 2048
    static let log2n: vDSP_Length = 12

    private let setup: FFTSetup
    private let realp: UnsafeMutablePointer<Float>
    private let imagp: UnsafeMutablePointer<Float>

    init() {
        setup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))!
        realp = UnsafeMutablePointer<Float>.allocate(capacity: Self.half)
        imagp = UnsafeMutablePointer<Float>.allocate(capacity: Self.half)
        realp.initialize(repeating: 0, count: Self.half)
        imagp.initialize(repeating: 0, count: Self.half)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        realp.deallocate()
        imagp.deallocate()
    }

    func forward(samples: [Float], window: [Float], outRe: inout [Float], outIm: inout [Float], offset: Int) {
        for k in 0..<Self.half {
            let i = k * 2
            realp[k] = samples[i] * window[i]
            imagp[k] = samples[i + 1] * window[i + 1]
        }
        var split = DSPSplitComplex(realp: realp, imagp: imagp)
        vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
        // vDSP scales the forward real FFT by 2; store true DFT bins.
        outRe[offset] = realp[0] * 0.5
        outIm[offset] = 0
        for k in 1..<Self.half {
            outRe[offset + k] = realp[k] * 0.5
            outIm[offset + k] = imagp[k] * 0.5
        }
        outRe[offset + Self.half] = imagp[0] * 0.5
        outIm[offset + Self.half] = 0
    }

    func inverse(re: [Float], im: [Float], window: [Float], output: inout [Float]) {
        realp[0] = re[0] * 2
        imagp[0] = re[Self.half] * 2
        for k in 1..<Self.half {
            realp[k] = re[k] * 2
            imagp[k] = im[k] * 2
        }
        var split = DSPSplitComplex(realp: realp, imagp: imagp)
        vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_INVERSE))
        // Inverse of the 2x-scaled packed spectrum yields 2N times the signal.
        let scale: Float = 1.0 / Float(2 * Self.n)
        for k in 0..<Self.half {
            let i = k * 2
            output[i] = realp[k] * scale * window[i]
            output[i + 1] = imagp[k] * scale * window[i + 1]
        }
    }
}

enum KaraokeStemResult: Sendable {
    case success(URL)
    case failure(String)
}

/// Memory-mapped 16-bit stereo 44.1 kHz vocal stem. Read-only and safe to share with the audio tap.
final class MappedVocalStem: @unchecked Sendable {
    private let pointer: UnsafeMutableRawPointer
    let frameCount: Int

    init?(url: URL) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            close(fd)
            return nil
        }
        let size = Int(info.st_size)
        guard size >= 4 else {
            close(fd)
            return nil
        }
        let invalidPointer = UnsafeMutableRawPointer(bitPattern: -1)
        guard let mapped = mmap(nil, size, PROT_READ, MAP_PRIVATE, fd, 0), mapped != invalidPointer else {
            close(fd)
            return nil
        }
        close(fd)
        pointer = mapped
        frameCount = size / 4
    }

    deinit {
        munmap(pointer, frameCount * 4)
    }

    /// Linearly interpolated vocal sample at `frame` (44.1 kHz frames).
    func sample(atFrame frame: Double) -> (Float, Float) {
        guard frame.isFinite, frame >= 0 else { return (0, 0) }
        let maxIndex = frameCount - 1
        guard maxIndex >= 0 else { return (0, 0) }
        if frame >= Double(frameCount) { return (0, 0) }
        if frame >= Double(maxIndex) {
            let pair = pair(at: maxIndex)
            return pair
        }
        let index = Int(frame)
        let fraction = Float(frame - Double(index))
        let a = pair(at: index)
        let b = pair(at: index + 1)
        return (a.0 + (b.0 - a.0) * fraction, a.1 + (b.1 - a.1) * fraction)
    }

    private func pair(at index: Int) -> (Float, Float) {
        let samples = pointer.assumingMemoryBound(to: Int16.self)
        let left = Float(samples[index * 2]) / 32_768.0
        let right = Float(samples[index * 2 + 1]) / 32_768.0
        return (left, right)
    }
}

/// Offline Spleeter vocal separation (ported from Prism's Sing): decodes the playing stream to
/// stereo 44.1 kHz float PCM, runs 512-frame STFT chunks through the vocals + accompaniment
/// networks, applies the soft mask to the mix spectrum and writes the vocal stem as 16-bit PCM.
enum KaraokeStemSeparator {
    static let rate: Double = 44_100
    private static let nFFT = 4096
    private static let hop = 1024
    private static let bins = 1024
    private static let frames = 512
    private static let spec = 2049
    private static let pad = 4096 - 1024
    private static let norm: Float = 1.5
    private static let extFrom = 896
    private static let eps: Float = 1e-10

    static func stemsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("PrismStems", isDirectory: true)
    }

    static func stemURL(for videoId: String) -> URL {
        let safe = videoId.map { character -> Character in
            if character.isLetter || character.isNumber || character == "_" || character == "-" {
                return character
            }
            return "_"
        }
        return stemsDirectory().appendingPathComponent(String(safe) + ".pcm")
    }

    static func separate(
        stream: ResolvedStream,
        videoId: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async -> KaraokeStemResult {
        let task = Task.detached(priority: .utility) { () -> KaraokeStemResult in
            do {
                progress(0.02)
                let audio = try await decodeAudio(stream: stream)
                if Task.isCancelled { return .failure("Cancelled") }
                progress(0.08)
                let url = try await runSpleeter(audio: audio, videoId: videoId, progress: progress)
                if Task.isCancelled { return .failure("Cancelled") }
                return .success(url)
            } catch is CancellationError {
                return .failure("Cancelled")
            } catch {
                return .failure(error.localizedDescription)
            }
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: Decode

    private static func decodeAudio(stream: ResolvedStream) async throws -> [Float] {
        guard let proxyURL = StreamResourceLoader.proxyURL(for: stream.url) else {
            throw SpleeterError(message: "Couldn't open the audio stream")
        }
        let loader = StreamResourceLoader(
            realURL: stream.url,
            mimeType: stream.mimeType,
            contentLength: stream.contentLength,
            onFailure: { _ in }
        )
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "com.prism.music.ios.stem-asset"))
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw SpleeterError(message: "No audio track to separate")
        }
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw SpleeterError(message: "Couldn't read the audio track")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw SpleeterError(message: reader.error?.localizedDescription ?? "Couldn't decode the song")
        }
        var samples: [Float] = []
        if let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            if seconds.isFinite, seconds > 0, seconds < 3600 {
                samples.reserveCapacity(Int(seconds * rate) * 2)
            }
        }
        var checkedFormat = false
        while reader.status == .reading {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            if !checkedFormat {
                if let format = CMSampleBufferGetFormatDescription(sampleBuffer),
                   let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    let float = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
                    let planar = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
                    let rateOK = abs(asbd.mSampleRate - rate) < 1.0
                    if !float || planar || asbd.mChannelsPerFrame != 2 || asbd.mBitsPerChannel != 32 || !rateOK {
                        throw SpleeterError(message: "Unexpected decoded audio format")
                    }
                }
                checkedFormat = true
            }
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            var pointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: nil,
                dataPointerOut: &pointer
            )
            if status == kCMBlockBufferNoErr, let pointer {
                let floats = UnsafeRawPointer(pointer).assumingMemoryBound(to: Float.self)
                samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: count))
            }
        }
        if reader.status == .failed {
            throw SpleeterError(message: reader.error?.localizedDescription ?? "Couldn't decode the song")
        }
        _ = loader
        guard samples.count >= 2 else {
            throw SpleeterError(message: "No audio decoded for separation")
        }
        return samples
    }

    // MARK: Spleeter STFT + ONNX

    private static func runSpleeter(
        audio: [Float],
        videoId: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let totalFrames = audio.count / 2
        let chunkCount = max(1, Int(ceil(Double(pad + totalFrames) / Double(frames * hop))))
        let accLength = (chunkCount * frames * hop + nFFT) * 2
        var accumulator = [Float](repeating: 0, count: accLength)
        var specRe = [Float](repeating: 0, count: 2 * frames * spec)
        var specIm = [Float](repeating: 0, count: 2 * frames * spec)
        var magnitudes = [Float](repeating: 0, count: 2 * frames * bins)
        var frameSamples = [Float](repeating: 0, count: nFFT)
        var maskedRe = [Float](repeating: 0, count: spec)
        var maskedIm = [Float](repeating: 0, count: spec)
        let window = (0..<nFFT).map { Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double($0) / Double(nFFT))) }
        let fft = SpleeterFFT()

        for chunk in 0..<chunkCount {
            if Task.isCancelled { throw CancellationError() }
            // Forward transforms + magnitudes.
            for channel in 0..<2 {
                for localFrame in 0..<frames {
                    let globalFrame = chunk * frames + localFrame
                    let songStart = globalFrame * hop - pad
                    for n in 0..<nFFT {
                        let index = songStart + n
                        frameSamples[n] = (index >= 0 && index < totalFrames) ? audio[index * 2 + channel] : 0
                    }
                    let specBase = (channel * frames + localFrame) * spec
                    fft.forward(samples: frameSamples, window: window, outRe: &specRe, outIm: &specIm, offset: specBase)
                    let magBase = (channel * frames + localFrame) * bins
                    for k in 0..<bins {
                        let re = specRe[specBase + k]
                        let im = specIm[specBase + k]
                        magnitudes[magBase + k] = sqrt(re * re + im * im)
                    }
                }
            }
            if Task.isCancelled { throw CancellationError() }
            let masks = try SpleeterEngine.shared.mask(input: magnitudes)
            // Inverse transforms with the mask applied to the mix spectrum.
            for channel in 0..<2 {
                for localFrame in 0..<frames {
                    let globalFrame = chunk * frames + localFrame
                    let paddedStart = globalFrame * hop
                    let magBase = (channel * frames + localFrame) * bins
                    let specBase = (channel * frames + localFrame) * spec
                    var topSum: Float = 0
                    for k in extFrom..<bins { topSum += masks[magBase + k] }
                    let extensionMask = topSum / Float(bins - extFrom)
                    for k in 0..<bins {
                        let mask = masks[magBase + k]
                        maskedRe[k] = specRe[specBase + k] * mask
                        maskedIm[k] = specIm[specBase + k] * mask
                    }
                    for k in bins..<spec {
                        maskedRe[k] = specRe[specBase + k] * extensionMask
                        maskedIm[k] = specIm[specBase + k] * extensionMask
                    }
                    fft.inverse(re: maskedRe, im: maskedIm, window: window, output: &frameSamples)
                    for n in 0..<nFFT {
                        let position = (paddedStart + n) * 2 + channel
                        if position < accumulator.count {
                            accumulator[position] += frameSamples[n]
                        }
                    }
                }
            }
            progress(0.08 + 0.82 * Double(chunk + 1) / Double(chunkCount))
        }
        if Task.isCancelled { throw CancellationError() }
        progress(0.92)
        let directory = stemsDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let finalURL = stemURL(for: videoId)
        let partURL = finalURL.appendingPathExtension("part")
        if FileManager.default.fileExists(atPath: partURL.path) {
            try? FileManager.default.removeItem(at: partURL)
        }
        FileManager.default.createFile(atPath: partURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: partURL)
        defer { try? handle.close() }
        let bufferFrames = 8192
        var buffer = [Int16](repeating: 0, count: bufferFrames * 2)
        var written = 0
        while written < totalFrames {
            if Task.isCancelled { throw CancellationError() }
            let count = min(bufferFrames, totalFrames - written)
            for i in 0..<count {
                let accIndex = (pad + written + i) * 2
                let left = max(-1, min(1, accumulator[accIndex] / norm))
                let right = max(-1, min(1, accumulator[accIndex + 1] / norm))
                buffer[i * 2] = Int16(max(-32_768, min(32_767, left * 32_767)))
                buffer[i * 2 + 1] = Int16(max(-32_768, min(32_767, right * 32_767)))
            }
            let data = buffer.withUnsafeBufferPointer { pointer in
                guard let base = pointer.baseAddress else { return Data() }
                return Data(buffer: UnsafeBufferPointer(start: base, count: count * 2))
            }
            try handle.write(contentsOf: data)
            written += count
        }
        try handle.close()
        if FileManager.default.fileExists(atPath: finalURL.path) {
            try FileManager.default.removeItem(at: finalURL)
        }
        try FileManager.default.moveItem(at: partURL, to: finalURL)
        progress(1.0)
        return finalURL
    }
}
