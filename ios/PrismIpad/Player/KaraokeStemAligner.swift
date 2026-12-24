import Accelerate
import Foundation
import os

/// Result of matching the separated vocal stem against what is actually playing.
struct KaraokeStemAlignment: Sendable {
    var matched: Bool = false
    var lagSeconds: Double = 0
}

/// Keeps a short ring of recent playback audio and periodically cross-correlates it with the
/// separated vocal stem (like Prism's VocalStemProcessor) to find the small decode offset between
/// the stem and the playing stream. ML subtraction is only enabled while the match is strong, so
/// a misaligned or missing stem falls back to the quick centre reduction instead of letting the
/// vocals come back.
final class KaraokeStemAligner: @unchecked Sendable {
    private struct Ring: Sendable {
        var samples: [Float] = []
        var capacity: Int = 0
        var writeIndex: Int = 0
        var count: Int = 0
        var sampleRate: Double = 48_000
        var nextTime: Double = .nan
    }

    private struct State: Sendable {
        var matched = false
        var lagSeconds: Double = 0
        var misses = 0
        var lastCheckedEndTime: Double = .nan
        var lastCheckWall: Double = 0
        var recheckRequested = true
        var stemGeneration = 0
    }

    private struct WindowSnapshot: Sendable {
        let samples: [Float]
        let startTime: Double
        let rate: Double
        let endTime: Double
    }

    private let ringLock = OSAllocatedUnfairLock(initialState: Ring())
    private let stateLock = OSAllocatedUnfairLock(initialState: State())
    private let stemLock = OSAllocatedUnfairLock<MappedVocalStem?>(initialState: nil)
    private let timerLock = NSLock()
    private let queue = DispatchQueue(label: "com.prism.music.ios.stem-align", qos: .utility)
    private var timer: DispatchSourceTimer?

    private let analysisRate: Double = 8_000
    private let windowSeconds: Double = 2.0
    private let maxLagSeconds: Double = 0.4
    private let minCorrelation: Float = 0.15
    private let minEnergy: Float = 1e-6

    // MARK: Lifecycle

    func start(sampleRate: Double) {
        let rate = sampleRate > 0 ? sampleRate : 48_000
        let capacity = max(Int(rate * 4.0), 1)
        ringLock.withLock { ring in
            ring.samples = [Float](repeating: 0, count: capacity)
            ring.capacity = capacity
            ring.writeIndex = 0
            ring.count = 0
            ring.sampleRate = rate
            ring.nextTime = .nan
        }
        stateLock.withLock { $0 = State() }
        timerLock.lock()
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + .milliseconds(350), repeating: .milliseconds(350))
        source.setEventHandler { [weak self] in self?.check() }
        timer = source
        timerLock.unlock()
        source.resume()
    }

    func stop() {
        timerLock.lock()
        timer?.cancel()
        timer = nil
        timerLock.unlock()
        ringLock.withLock { ring in
            ring.count = 0
            ring.writeIndex = 0
            ring.nextTime = .nan
        }
        stateLock.withLock { $0 = State() }
    }

    /// Sets the vocal stem being aligned against playback. `keepAlignment` swaps between the
    /// quick and full stems of the same song, which are sample-aligned to each other, without
    /// dropping the already-found lag.
    func setStem(_ stem: MappedVocalStem?, keepAlignment: Bool = false) {
        stemLock.withLock { $0 = stem }
        stateLock.withLock { state in
            state.stemGeneration &+= 1
            state.lastCheckedEndTime = .nan
            if keepAlignment {
                state.misses = 0
            } else {
                state.matched = false
                state.lagSeconds = 0
                state.misses = 0
                state.lastCheckWall = 0
                state.recheckRequested = true
            }
        }
    }

    /// Asks the aligner to verify the lag as soon as a full window is available again (after a
    /// seek or restart), without dropping a working alignment in the meantime.
    func requestRecheck() {
        // Drop the old playback window as well, so a seek is re-aligned from audio after the
        // seek rather than from the previous position.
        ringLock.withLock { ring in
            ring.count = 0
            ring.writeIndex = 0
            ring.nextTime = .nan
        }
        stateLock.withLock { $0.recheckRequested = true }
    }

    func currentAlignment() -> KaraokeStemAlignment {
        stateLock.withLock { state in
            KaraokeStemAlignment(matched: state.matched, lagSeconds: state.lagSeconds)
        }
    }

    // MARK: Recording (called on the audio thread)

    func recordPlanarFloat(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frames: Int,
        startTime: Double,
        rate: Double
    ) {
        guard startTime.isFinite, frames > 0 else { return }
        ringLock.withLock { ring in
            guard ring.capacity > 0 else { return }
            if ring.nextTime.isFinite && abs(startTime - ring.nextTime) > 0.05 {
                ring.writeIndex = 0
                ring.count = 0
            }
            ring.nextTime = startTime + Double(frames) / rate
            for i in 0..<frames {
                ring.samples[ring.writeIndex] = (left[i] + right[i]) * 0.5
                ring.writeIndex += 1
                if ring.writeIndex >= ring.capacity { ring.writeIndex = 0 }
                if ring.count < ring.capacity { ring.count += 1 }
            }
        }
    }

    func recordInterleavedFloat(
        samples: UnsafePointer<Float>,
        stride: Int,
        frames: Int,
        startTime: Double,
        rate: Double
    ) {
        guard startTime.isFinite, frames > 0, stride >= 2 else { return }
        ringLock.withLock { ring in
            guard ring.capacity > 0 else { return }
            if ring.nextTime.isFinite && abs(startTime - ring.nextTime) > 0.05 {
                ring.writeIndex = 0
                ring.count = 0
            }
            ring.nextTime = startTime + Double(frames) / rate
            for i in 0..<frames {
                let base = i * stride
                ring.samples[ring.writeIndex] = (samples[base] + samples[base + 1]) * 0.5
                ring.writeIndex += 1
                if ring.writeIndex >= ring.capacity { ring.writeIndex = 0 }
                if ring.count < ring.capacity { ring.count += 1 }
            }
        }
    }

    func recordPlanarInt16(
        left: UnsafePointer<Int16>,
        right: UnsafePointer<Int16>,
        frames: Int,
        startTime: Double,
        rate: Double
    ) {
        guard startTime.isFinite, frames > 0 else { return }
        ringLock.withLock { ring in
            guard ring.capacity > 0 else { return }
            if ring.nextTime.isFinite && abs(startTime - ring.nextTime) > 0.05 {
                ring.writeIndex = 0
                ring.count = 0
            }
            ring.nextTime = startTime + Double(frames) / rate
            for i in 0..<frames {
                let mono = (Float(left[i]) + Float(right[i])) / 65_536.0
                ring.samples[ring.writeIndex] = mono
                ring.writeIndex += 1
                if ring.writeIndex >= ring.capacity { ring.writeIndex = 0 }
                if ring.count < ring.capacity { ring.count += 1 }
            }
        }
    }

    func recordInterleavedInt16(
        samples: UnsafePointer<Int16>,
        stride: Int,
        frames: Int,
        startTime: Double,
        rate: Double
    ) {
        guard startTime.isFinite, frames > 0, stride >= 2 else { return }
        ringLock.withLock { ring in
            guard ring.capacity > 0 else { return }
            if ring.nextTime.isFinite && abs(startTime - ring.nextTime) > 0.05 {
                ring.writeIndex = 0
                ring.count = 0
            }
            ring.nextTime = startTime + Double(frames) / rate
            for i in 0..<frames {
                let base = i * stride
                let mono = (Float(samples[base]) + Float(samples[base + 1])) / 65_536.0
                ring.samples[ring.writeIndex] = mono
                ring.writeIndex += 1
                if ring.writeIndex >= ring.capacity { ring.writeIndex = 0 }
                if ring.count < ring.capacity { ring.count += 1 }
            }
        }
    }

    // MARK: Alignment

    private func check() {
        let stem = stemLock.withLock { $0 }
        let generation = stateLock.withLock { $0.stemGeneration }
        guard let stem else {
            stateLock.withLock { state in
                guard state.stemGeneration == generation else { return }
                state.matched = false
                state.lagSeconds = 0
                state.misses = 0
            }
            return
        }

        let now = Date().timeIntervalSinceReferenceDate
        let skip = stateLock.withLock { state -> Bool in
            guard state.stemGeneration == generation else { return true }
            return state.matched && !state.recheckRequested && now - state.lastCheckWall < 20
        }
        if skip { return }

        let snapshot = ringLock.withLock { ring -> WindowSnapshot? in
            guard ring.capacity > 0, ring.count > 0 else { return nil }
            let rate = ring.sampleRate
            let want = Int(windowSeconds * rate)
            guard want > 0, ring.count >= want else { return nil }
            let startIndex = (ring.writeIndex - want + ring.capacity) % ring.capacity
            var samples = [Float](repeating: 0, count: want)
            for i in 0..<want {
                samples[i] = ring.samples[(startIndex + i) % ring.capacity]
            }
            let end = ring.nextTime
            return WindowSnapshot(
                samples: samples,
                startTime: end - Double(want) / rate,
                rate: rate,
                endTime: end
            )
        }
        guard let snapshot = snapshot, snapshot.endTime.isFinite else { return }
        let window = snapshot.samples
        let windowStart = snapshot.startTime
        let windowRate = snapshot.rate
        let endTime = snapshot.endTime

        let alreadyChecked = stateLock.withLock { state -> Bool in
            state.stemGeneration == generation && state.lastCheckedEndTime == endTime
        }
        if alreadyChecked { return }

        let proceed = stateLock.withLock { state -> Bool in
            guard state.stemGeneration == generation else { return false }
            if state.matched, !state.recheckRequested, now - state.lastCheckWall < 20 {
                return false
            }
            state.lastCheckWall = now
            state.recheckRequested = false
            return true
        }
        if !proceed { return }

        let musicCount = Int(Double(window.count) / windowRate * analysisRate)
        guard musicCount > Int(analysisRate * 0.5) else { return }
        var music = [Float](repeating: 0, count: musicCount)
        for i in 0..<musicCount {
            let pos = Double(i) / analysisRate * windowRate
            let idx = min(Int(pos), window.count - 1)
            let next = min(idx + 1, window.count - 1)
            let frac = Float(pos - Double(idx))
            music[i] = window[idx] + (window[next] - window[idx]) * frac
        }

        let maxLagSamples = Int(maxLagSeconds * analysisRate)
        let stemCount = musicCount + 2 * maxLagSamples
        let stemStart = windowStart - maxLagSeconds
        let stemRate = KaraokeStemSeparator.rate
        var stemMono = [Float](repeating: 0, count: stemCount)
        for i in 0..<stemCount {
            let time = stemStart + Double(i) / analysisRate
            stemMono[i] = stem.sampleMono(atFrame: time * stemRate)
        }

        var musicEnergy: Float = 0
        for value in music { musicEnergy += value * value }
        guard musicEnergy / Float(max(musicCount, 1)) > minEnergy else {
            markChecked(generation: generation, endTime: endTime)
            return
        }

        var prefix = [Float](repeating: 0, count: stemCount + 1)
        for i in 0..<stemCount {
            prefix[i + 1] = prefix[i] + stemMono[i] * stemMono[i]
        }

        var bestRho: Float?
        var bestOffset = 0
        let step = 2
        let lastOffset = stemCount - musicCount
        music.withUnsafeBufferPointer { musicPointer in
            stemMono.withUnsafeBufferPointer { stemPointer in
                guard let musicBase = musicPointer.baseAddress,
                      let stemBase = stemPointer.baseAddress else { return }
                var offset = 0
                while offset <= lastOffset {
                    var dot: Float = 0
                    vDSP_dotpr(
                        musicBase,
                        1,
                        stemBase.advanced(by: offset),
                        1,
                        &dot,
                        vDSP_Length(musicCount)
                    )
                    let stemEnergy = prefix[offset + musicCount] - prefix[offset]
                    if stemEnergy / Float(max(musicCount, 1)) > minEnergy {
                        let rho = dot / sqrt(musicEnergy * stemEnergy + 1e-12)
                        if bestRho == nil || rho > (bestRho ?? 0) {
                            bestRho = rho
                            bestOffset = offset
                        }
                    }
                    offset += step
                }
            }
        }

        guard let bestRho else {
            // No usable vocal energy in this window (instrumental break or silence). Keep the
            // current alignment and lag: Prism leaves Sing on through these stretches instead of
            // falling back to the centre-channel reduction.
            markChecked(generation: generation, endTime: endTime)
            return
        }

        let bestStemEnergy = prefix[bestOffset + musicCount] - prefix[bestOffset]
        let stemEnergyRatio = bestStemEnergy / max(musicEnergy, 1e-12)
        let coarseLag = Double(bestOffset - maxLagSamples) / analysisRate
        let matched = bestRho >= minCorrelation
        // The 8 kHz coarse search resolves lag only to 0.25 ms (about 11 samples at
        // 44.1 kHz); subtracting a vocal stem at that offset comb-filters the voice. Refine to
        // near sample accuracy at the playback rate before subtracting. If the fine check is
        // unreliable (a mostly quiet stretch), keep any existing alignment rather than applying
        // the rounded coarse lag.
        let refinedLag = matched
            ? refineLag(stem: stem, window: window, windowStart: windowStart, windowRate: windowRate, coarseLag: coarseLag)
            : nil
        stateLock.withLock { state in
            guard state.stemGeneration == generation else { return }
            state.lastCheckedEndTime = endTime
            if let refinedLag {
                state.matched = true
                state.lagSeconds = refinedLag
                state.misses = 0
            } else if matched {
                if state.matched { state.misses = 0 }
            } else if state.matched, bestRho >= 0 {
                // Only count a genuinely weak match while vocals are actually present; a quiet
                // stem in an instrumental does not mean the alignment was lost.
                if stemEnergyRatio > 0.03 {
                    state.misses += 1
                    if state.misses >= 4 {
                        state.matched = false
                        state.lagSeconds = 0
                        state.misses = 0
                    }
                } else {
                    state.misses = 0
                }
            }
        }
    }

    /// Sample-accurate refinement around the coarse 8 kHz peak: correlate the last half second
    /// of playback audio (at its full sample rate) with the stem at 1/8-stem-sample steps over
    /// the coarse search's worst-case rounding, then interpolate the correlation peak.
    private func refineLag(
        stem: MappedVocalStem,
        window: [Float],
        windowStart: Double,
        windowRate: Double,
        coarseLag: Double
    ) -> Double? {
        let fineCount = min(window.count, Int(windowRate * 0.75))
        guard fineCount > 256 else { return nil }
        let startIndex = window.count - fineCount
        let musicTimeStart = windowStart + Double(startIndex) / windowRate
        var musicEnergy: Float = 0
        for i in 0..<fineCount {
            let value = window[startIndex + i]
            musicEnergy += value * value
        }
        guard musicEnergy > 1e-8 else { return nil }
        let stemRate = KaraokeStemSeparator.rate
        let fineRange = 0.00016 // covers the coarse step's +/- 0.125 ms rounding
        let steps = max(2, Int((2 * fineRange) * stemRate * 8))
        let stepSize = (2 * fineRange) / Double(steps)
        let frameStep = stemRate / windowRate
        var rhos = [Float](repeating: -2, count: steps + 1)
        var bestIndex = 0
        var bestRho: Float = -2
        var bestStemEnergy: Float = 0
        for stepIndex in 0...steps {
            let lag = coarseLag - fineRange + Double(stepIndex) * stepSize
            var frame = (musicTimeStart + lag) * stemRate
            var dot: Float = 0
            var stemEnergy: Float = 0
            for i in 0..<fineCount {
                let vocal = stem.sampleMono(atFrame: frame)
                let music = window[startIndex + i]
                dot += music * vocal
                stemEnergy += vocal * vocal
                frame += frameStep
            }
            let rho = dot / sqrt(musicEnergy * stemEnergy + 1e-12)
            rhos[stepIndex] = rho
            if rho > bestRho {
                bestRho = rho
                bestIndex = stepIndex
                bestStemEnergy = stemEnergy
            }
        }
        guard bestRho > 0.03, bestStemEnergy > 1e-8 else { return nil }
        var refined = coarseLag - fineRange + Double(bestIndex) * stepSize
        if bestIndex > 0, bestIndex < steps {
            let y0 = rhos[bestIndex - 1]
            let y1 = rhos[bestIndex]
            let y2 = rhos[bestIndex + 1]
            let denom = y0 - 2 * y1 + y2
            if abs(denom) > 1e-7 {
                let shift = max(-1, min(1, 0.5 * (y0 - y2) / denom))
                refined += Double(shift) * stepSize
            }
        }
        return refined
    }

    private func markChecked(generation: Int, endTime: Double) {
        stateLock.withLock { state in
            guard state.stemGeneration == generation else { return }
            state.lastCheckedEndTime = endTime
            state.misses = 0
        }
    }
}
