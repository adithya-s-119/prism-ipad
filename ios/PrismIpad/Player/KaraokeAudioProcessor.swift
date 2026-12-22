import AVFoundation
import AudioToolbox
import Foundation
import MediaToolbox
import os

/// Karaoke audio tap: lowers centre-panned vocals while the song plays (like Prism's Sing, in a
/// lightweight form). It uses a mid/side centre extraction: vocals are mostly identical in both
/// channels, so subtracting a smoothed share of the centre (above a low-passed bass band so
/// kick/bass survive) from left and right turns the vocals down. `reduction` is 0 (original) to
/// 1 (vocals out).
final class KaraokeAudioProcessor {
    private let reductionLock = OSAllocatedUnfairLock(initialState: Float(0))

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

    init(reduction: Float) {
        setReduction(reduction)
    }

    func setReduction(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        reductionLock.withLock { $0 = clamped }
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
            let status = MTAudioProcessingTapGetSourceAudio(
                tap,
                numberFrames,
                bufferListInOut,
                flagsOut,
                nil,
                numberFramesOut
            )
            guard status == noErr else { return }
            processor.process(bufferList: bufferListInOut, frames: Int(numberFramesOut.pointee))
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
        prepared = true
    }

    fileprivate func unprepare() {
        prepared = false
        lowMid = 0
        current = 0
    }

    fileprivate func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard prepared, frames > 0, channels >= 2 else { return }
        let target = reductionLock.withLock { $0 }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if isInterleaved {
            processInterleaved(buffers: buffers, frames: frames, target: target)
        } else {
            processPlanar(buffers: buffers, frames: frames, target: target)
        }
    }

    private func processPlanar(buffers: UnsafeMutableAudioBufferListPointer, frames: Int, target: Float) {
        guard buffers.count >= 2,
              let leftRaw = buffers[0].mData,
              let rightRaw = buffers[1].mData else { return }
        if isFloat && bitsPerChannel == 32 {
            let left = leftRaw.assumingMemoryBound(to: Float.self)
            let right = rightRaw.assumingMemoryBound(to: Float.self)
            for frame in 0..<frames {
                let (nl, nr) = processed(left[frame], right[frame], target: target)
                left[frame] = nl
                right[frame] = nr
            }
        } else if !isFloat && bitsPerChannel == 16 {
            let left = leftRaw.assumingMemoryBound(to: Int16.self)
            let right = rightRaw.assumingMemoryBound(to: Int16.self)
            for frame in 0..<frames {
                let l = Float(left[frame]) / 32_768
                let r = Float(right[frame]) / 32_768
                let (nl, nr) = processed(l, r, target: target)
                left[frame] = Int16(max(-32_768, min(32_767, nl * 32_768)))
                right[frame] = Int16(max(-32_768, min(32_767, nr * 32_768)))
            }
        }
    }

    private func processInterleaved(buffers: UnsafeMutableAudioBufferListPointer, frames: Int, target: Float) {
        guard let raw = buffers[0].mData else { return }
        let stride = channels
        if isFloat && bitsPerChannel == 32 {
            let samples = raw.assumingMemoryBound(to: Float.self)
            for frame in 0..<frames {
                let base = frame * stride
                let (nl, nr) = processed(samples[base], samples[base + 1], target: target)
                samples[base] = nl
                samples[base + 1] = nr
            }
        } else if !isFloat && bitsPerChannel == 16 {
            let samples = raw.assumingMemoryBound(to: Int16.self)
            for frame in 0..<frames {
                let base = frame * stride
                let l = Float(samples[base]) / 32_768
                let r = Float(samples[base + 1]) / 32_768
                let (nl, nr) = processed(l, r, target: target)
                samples[base] = Int16(max(-32_768, min(32_767, nl * 32_768)))
                samples[base + 1] = Int16(max(-32_768, min(32_767, nr * 32_768)))
            }
        }
    }

    private func processed(_ left: Float, _ right: Float, target: Float) -> (Float, Float) {
        current += (target - current) * smooth
        let mid = (left + right) * 0.5
        lowMid += lowAlpha * (mid - lowMid)
        let amount = current
        if amount <= 0.0005 { return (left, right) }
        let voiceBand = mid - lowMid
        let newLeft = left - amount * voiceBand
        let newRight = right - amount * voiceBand
        return (clamp(newLeft), clamp(newRight))
    }

    private func clamp(_ value: Float) -> Float {
        max(-1, min(1, value))
    }
}
