import AVFoundation
import AudioToolbox
import CoreMedia
import Foundation
import MediaToolbox
import os

/// Karaoke audio tap: lowers centre-panned vocals while the song plays (like Prism's Sing, in a
/// lightweight form). It uses a mid/side centre extraction: vocals are mostly identical in both
/// channels, so subtracting a smoothed share of the centre (above a low-passed bass band so
/// kick/bass survive) from left and right turns the vocals down. `reduction` is 0 (original) to
/// 1 (vocals out).
final class KaraokeAudioProcessor {
    private struct PlaybackReference: Sendable {
        var time: Double = .nan
        var generation = 0
    }

    private let reductionLock = OSAllocatedUnfairLock(initialState: Float(0))
    private let stemLock = OSAllocatedUnfairLock<MappedVocalStem?>(initialState: nil)
    private let referenceLock = OSAllocatedUnfairLock(initialState: PlaybackReference())
    private let aligner = KaraokeStemAligner()

    // Audio-thread state, set in prepare().
    private var sampleRate: Float = 48_000
    private var channels: Int = 2
    private var isFloat: Bool = true
    private var isInterleaved: Bool = false
    private var bitsPerChannel: Int = 32
    private var prepared: Bool = false
    private var smooth: Float = 0.002
    private var lowAlpha: Float = 0.02
    private var lowMid: Float = 0
    private var current: Float = 0
    private var mlBlend: Float = 0
    // Audio-thread fallback clock for taps whose timeRange is invalid or stuck.
    private var playhead: Double = .nan
    private var lastReportedStart: Double = .nan
    private var seenReferenceGeneration = -1

    init(reduction: Float) {
        setReduction(reduction)
    }

    func setReduction(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        reductionLock.withLock { $0 = clamped }
    }

    /// Seeds the fallback tap clock when AVFoundation reports no usable asset time range.
    func setReferenceTime(_ time: TimeInterval) {
        guard time.isFinite else { return }
        let clamped = max(0, time)
        referenceLock.withLock { reference in
            reference.time = clamped
            reference.generation &+= 1
        }
    }

    /// Short status for Settings: whether the stem is currently matched to playback.
    var alignmentDescription: String? {
        guard stemLock.withLock({ $0 }) != nil else { return nil }
        return aligner.currentAlignment().matched ? "ML vocals ready (aligned)" : "ML vocals ready (aligning...)"
    }

    func setVocalStem(_ stem: MappedVocalStem?) {
        // Disable ML subtraction before swapping the stem so the audio thread never pairs a new
        // stem with the previous alignment.
        aligner.setStem(stem)
        stemLock.withLock { $0 = stem }
    }

    func makeTap() -> MTAudioProcessingTap? {
        let clientInfo = Unmanaged.passRetained(self).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: clientInfo
        ) { _, clientInfo, tapStorageOut in
            tapStorageOut.pointee = clientInfo
        } finalize: { tap in
            let storage = MTAudioProcessingTapGetStorage(tap)
            Unmanaged<KaraokeAudioProcessor>.fromOpaque(storage).release()
        } prepare: { tap, _, processingFormat in
            let storage = MTAudioProcessingTapGetStorage(tap)
            let processor = Unmanaged<KaraokeAudioProcessor>.fromOpaque(storage).takeUnretainedValue()
            processor.prepare(format: processingFormat.pointee)
        } unprepare: { tap in
            let storage = MTAudioProcessingTapGetStorage(tap)
            let processor = Unmanaged<KaraokeAudioProcessor>.fromOpaque(storage).takeUnretainedValue()
            processor.unprepare()
        } process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
            let storage = MTAudioProcessingTapGetStorage(tap)
            let processor = Unmanaged<KaraokeAudioProcessor>.fromOpaque(storage).takeUnretainedValue()
            var timeRange = CMTimeRange()
            let status = MTAudioProcessingTapGetSourceAudio(
                tap,
                numberFrames,
                bufferListInOut,
                flagsOut,
                &timeRange,
                numberFramesOut
            )
            guard status == noErr else { return }
            let startTime = timeRange.start.seconds
            processor.process(
                bufferList: bufferListInOut,
                frames: Int(numberFramesOut.pointee),
                startTime: startTime.isFinite ? startTime : Double.nan
            )
        }
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr, let tap else {
            Unmanaged<KaraokeAudioProcessor>.fromOpaque(clientInfo).release()
            return nil
        }
        return tap
    }

    fileprivate func prepare(format: AudioStreamBasicDescription) {
        let rate = format.mSampleRate > 0 ? Float(format.mSampleRate) : 48_000
        sampleRate = rate
        channels = Int(format.mChannelsPerFrame)
        isFloat = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        isInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
        bitsPerChannel = Int(format.mBitsPerChannel)
        // Keep low frequencies (kick/bass) from being pulled out with the centre.
        lowAlpha = 1 - exp(-2 * Float.pi * 140 / rate)
        // ~12 ms glide so toggling or moving the slider never clicks.
        smooth = 1 - exp(-1 / (0.012 * rate))
        lowMid = 0
        current = 0
        mlBlend = 0
        playhead = .nan
        lastReportedStart = .nan
        prepared = true
        aligner.start(sampleRate: Double(rate))
    }

    fileprivate func unprepare() {
        prepared = false
        lowMid = 0
        current = 0
        mlBlend = 0
        playhead = .nan
        lastReportedStart = .nan
        aligner.stop()
    }

    fileprivate func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int, startTime reportedStart: Double) {
        guard prepared, frames > 0, channels >= 2 else { return }
        let startTime = effectiveStartTime(reported: reportedStart, frames: frames)
        let target = reductionLock.withLock { $0 }
        let stem = stemLock.withLock { $0 }
        let alignment = aligner.currentAlignment()
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if isInterleaved {
            processInterleaved(
                buffers: buffers,
                frames: frames,
                target: target,
                startTime: startTime,
                stem: stem,
                alignment: alignment
            )
        } else {
            processPlanar(
                buffers: buffers,
                frames: frames,
                target: target,
                startTime: startTime,
                stem: stem,
                alignment: alignment
            )
        }
    }

    /// Asset time for this buffer. Uses AVFoundation's timeRange when it is valid and advances;
    /// falls back to a sample-accurate clock (anchored by the player's current time) otherwise.
    private func effectiveStartTime(reported: Double, frames: Int) -> Double {
        let frameDuration = Double(frames) / Double(max(sampleRate, 1))
        let reference = referenceLock.withLock { $0 }
        var effective: Double?
        if reported.isFinite {
            let advanced = !lastReportedStart.isFinite || abs(reported - lastReportedStart) > 1e-6
            if advanced {
                effective = reported
            }
            lastReportedStart = reported
        }
        if effective == nil {
            if playhead.isFinite, reference.generation == seenReferenceGeneration {
                effective = playhead
            } else if reference.time.isFinite {
                effective = reference.time
                seenReferenceGeneration = reference.generation
            } else if playhead.isFinite {
                effective = playhead
            } else {
                effective = 0
                if reference.generation == 0 {
                    seenReferenceGeneration = 0
                }
            }
        } else if reference.generation != seenReferenceGeneration {
            // Keep the reference generation current when the tap's own time range is working.
            seenReferenceGeneration = reference.generation
        }
        let value = effective ?? 0
        playhead = value + frameDuration
        return value
    }

    private func processPlanar(
        buffers: UnsafeMutableAudioBufferListPointer,
        frames: Int,
        target: Float,
        startTime: Double,
        stem: MappedVocalStem?,
        alignment: KaraokeStemAlignment
    ) {
        guard buffers.count >= 2,
              let leftRaw = buffers[0].mData,
              let rightRaw = buffers[1].mData else { return }
        let rate = Double(sampleRate)
        if isFloat && bitsPerChannel == 32 {
            let left = leftRaw.assumingMemoryBound(to: Float.self)
            let right = rightRaw.assumingMemoryBound(to: Float.self)
            aligner.recordPlanarFloat(left: left, right: right, frames: frames, startTime: startTime, rate: rate)
            for frame in 0..<frames {
                let time = startTime + Double(frame) / rate
                let (nl, nr) = processed(
                    left[frame],
                    right[frame],
                    target: target,
                    time: time,
                    stem: stem,
                    alignment: alignment
                )
                left[frame] = nl
                right[frame] = nr
            }
        } else if !isFloat && bitsPerChannel == 16 {
            let left = leftRaw.assumingMemoryBound(to: Int16.self)
            let right = rightRaw.assumingMemoryBound(to: Int16.self)
            aligner.recordPlanarInt16(left: left, right: right, frames: frames, startTime: startTime, rate: rate)
            for frame in 0..<frames {
                let time = startTime + Double(frame) / rate
                let l = Float(left[frame]) / 32_768
                let r = Float(right[frame]) / 32_768
                let (nl, nr) = processed(
                    l,
                    r,
                    target: target,
                    time: time,
                    stem: stem,
                    alignment: alignment
                )
                left[frame] = Int16(max(-32_768, min(32_767, nl * 32_768)))
                right[frame] = Int16(max(-32_768, min(32_767, nr * 32_768)))
            }
        }
    }

    private func processInterleaved(
        buffers: UnsafeMutableAudioBufferListPointer,
        frames: Int,
        target: Float,
        startTime: Double,
        stem: MappedVocalStem?,
        alignment: KaraokeStemAlignment
    ) {
        guard let raw = buffers[0].mData else { return }
        let stride = channels
        let rate = Double(sampleRate)
        if isFloat && bitsPerChannel == 32 {
            let samples = raw.assumingMemoryBound(to: Float.self)
            aligner.recordInterleavedFloat(samples: samples, stride: stride, frames: frames, startTime: startTime, rate: rate)
            for frame in 0..<frames {
                let time = startTime + Double(frame) / rate
                let base = frame * stride
                let (nl, nr) = processed(
                    samples[base],
                    samples[base + 1],
                    target: target,
                    time: time,
                    stem: stem,
                    alignment: alignment
                )
                samples[base] = nl
                samples[base + 1] = nr
            }
        } else if !isFloat && bitsPerChannel == 16 {
            let samples = raw.assumingMemoryBound(to: Int16.self)
            aligner.recordInterleavedInt16(samples: samples, stride: stride, frames: frames, startTime: startTime, rate: rate)
            for frame in 0..<frames {
                let time = startTime + Double(frame) / rate
                let base = frame * stride
                let l = Float(samples[base]) / 32_768
                let r = Float(samples[base + 1]) / 32_768
                let (nl, nr) = processed(
                    l,
                    r,
                    target: target,
                    time: time,
                    stem: stem,
                    alignment: alignment
                )
                samples[base] = Int16(max(-32_768, min(32_767, nl * 32_768)))
                samples[base + 1] = Int16(max(-32_768, min(32_767, nr * 32_768)))
            }
        }
    }

    private func processed(
        _ left: Float,
        _ right: Float,
        target: Float,
        time: Double,
        stem: MappedVocalStem?,
        alignment: KaraokeStemAlignment
    ) -> (Float, Float) {
        current += (target - current) * smooth
        let mid = (left + right) * 0.5
        lowMid += lowAlpha * (mid - lowMid)
        let amount = current
        let quickL: Float
        let quickR: Float
        if amount <= 0.0005 {
            quickL = left
            quickR = right
        } else {
            let voiceBand = mid - lowMid
            quickL = left - amount * voiceBand
            quickR = right - amount * voiceBand
        }
        let hasML = stem != nil && alignment.matched && amount > 0.0005 && time.isFinite
        mlBlend += ((hasML ? 1 : 0) - mlBlend) * smooth
        if mlBlend > 0.001, let stem, alignment.matched, amount > 0.0005, time.isFinite {
            let vocal = stem.sample(atFrame: (time + alignment.lagSeconds) * KaraokeStemSeparator.rate)
            let mlL = left - amount * vocal.0
            let mlR = right - amount * vocal.1
            let outL = quickL + (mlL - quickL) * mlBlend
            let outR = quickR + (mlR - quickR) * mlBlend
            return (clamp(outL), clamp(outR))
        }
        return (clamp(quickL), clamp(quickR))
    }

    private func clamp(_ value: Float) -> Float {
        max(-1, min(1, value))
    }
}
