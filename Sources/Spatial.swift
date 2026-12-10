import AudioToolbox
import Foundation

/// Spatial Audio for any headphones or speakers, rendered by Apple's AUSpatialMixer: the same renderer, HRTF
/// and room model as spatial audio on AirPods. Stereo goes in as two far-field speakers in front of you
/// (an "ambience bed"); the renderer places them around your head for the output you're using: headphones,
/// a Mac's built-in speakers, or external speakers. With AirPods (and other headphones that report head
/// movement) it can follow your head, and it uses your Personalized Spatial Audio profile when you have one.
final class SpatialRenderer {
    private var unit: AudioUnit?
    private let bufferList: UnsafeMutableAudioBufferListPointer
    private var input: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>)?
    private let outL: UnsafeMutablePointer<Float>
    private let outR: UnsafeMutablePointer<Float>
    private var reverb: AudioUnit?
    private let reverbList: UnsafeMutableAudioBufferListPointer
    private let revL: UnsafeMutablePointer<Float>
    private let revR: UnsafeMutablePointer<Float>
    private var wet: Float = 0
    private let capacity = 8192
    private var sampleTime = 0.0
    /// Level matching: the renderer's output, brought back to the loudness of the stereo it was given.
    private(set) var makeup: Float = 1
    private(set) var latencySeconds = 0.0
    private(set) var isPersonalized = false
    private(set) var ok = false

    init(rate: Double, mode: SpatialMode, room: SpatialRoom, outputType: UInt32) {
        bufferList = AudioBufferList.allocate(maximumBuffers: 2)
        outL = .allocate(capacity: capacity)
        outR = .allocate(capacity: capacity)
        reverbList = AudioBufferList.allocate(maximumBuffers: 2)
        revL = .allocate(capacity: capacity)
        revR = .allocate(capacity: capacity)
        ok = setUp(rate: rate, mode: mode, room: room, outputType: outputType)
        if ok { makeup = calibrate(rate: rate) }
    }

    deinit {
        if let unit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        if let reverb {
            AudioUnitUninitialize(reverb)
            AudioComponentInstanceDispose(reverb)
        }
        free(bufferList.unsafeMutablePointer)
        free(reverbList.unsafeMutablePointer)
        outL.deallocate(); outR.deallocate(); revL.deallocate(); revR.deallocate()
    }

    private func setUp(rate: Double, mode: SpatialMode, room: SpatialRoom, outputType: UInt32) -> Bool {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_SpatialMixer,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &desc) else { return false }
        var u: AudioUnit?
        guard AudioComponentInstanceNew(component, &u) == noErr, let u else { return false }
        unit = u

        func set<T>(_ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: T) -> Bool {
            var v = value
            return AudioUnitSetProperty(u, property, scope, element, &v, UInt32(MemoryLayout<T>.size)) == noErr
        }

        var buses: UInt32 = 1
        _ = AudioUnitSetProperty(u, kAudioUnitProperty_ElementCount, kAudioUnitScope_Input, 0, &buses, 4)
        var format = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                                 mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
                                                 mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
                                                 mBitsPerChannel: 32, mReserved: 0)
        guard set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, format),
              set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, format) else { return false }
        format.mChannelsPerFrame = 2
        var stereo = AudioChannelLayout()
        stereo.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
        _ = set(kAudioUnitProperty_AudioChannelLayout, kAudioUnitScope_Input, 0, stereo)
        _ = set(kAudioUnitProperty_AudioChannelLayout, kAudioUnitScope_Output, 0, stereo)
        _ = set(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, UInt32(capacity))

        // Apple's own renderer for the output in use, with the two channels as speakers around you.
        guard set(kAudioUnitProperty_SpatializationAlgorithm, kAudioUnitScope_Input, 0, UInt32(7) /* kSpatializationAlgorithm_UseOutputType */),
              set(kAudioUnitProperty_SpatialMixerSourceMode, kAudioUnitScope_Input, 0, UInt32(3) /* kSpatialMixerSourceMode_AmbienceBed */),
              set(kAudioUnitProperty_SpatialMixerOutputType, kAudioUnitScope_Global, 0, outputType) else { return false }
        if outputType == 1 {
            _ = set(kAudioUnitProperty_SpatialMixerPersonalizedHRTFMode, kAudioUnitScope_Global, 0, UInt32(2))   // Auto: follow macOS
            _ = set(kAudioUnitProperty_SpatialMixerEnableHeadTracking, kAudioUnitScope_Global, 0, UInt32(mode == .headTracked ? 1 : 0))
        }
        // Apple's output-type renderer has no room of its own (its internal reverb only works with the older
        // algorithms), so the room comes from Apple's Matrix Reverb running alongside it.
        _ = set(kAudioUnitProperty_UsesInternalReverb, kAudioUnitScope_Global, 0, UInt32(0))

        var callback = AURenderCallbackStruct(inputProc: { refCon, _, _, _, frames, ioData in
            let me = Unmanaged<SpatialRenderer>.fromOpaque(refCon).takeUnretainedValue()
            guard let ioData, let src = me.input else { return noErr }
            let list = UnsafeMutableAudioBufferListPointer(ioData)
            let n = Int(frames)
            if list.count >= 2, let a = list[0].mData, let b = list[1].mData {
                memcpy(a, src.0, n * 4); memcpy(b, src.1, n * 4)
            }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        guard AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                                   UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr else { return false }
        guard AudioUnitInitialize(u) == noErr else { return false }
        if room != .none { setUpRoom(rate: rate, room: room, format: format) }

        var personalized: UInt32 = 0
        var size = UInt32(4)
        if AudioUnitGetProperty(u, kAudioUnitProperty_SpatialMixerAnyInputIsUsingPersonalizedHRTF, kAudioUnitScope_Global, 0, &personalized, &size) == noErr {
            isPersonalized = personalized != 0
        }
        var latency: Float64 = 0
        size = UInt32(MemoryLayout<Float64>.size)
        if AudioUnitGetProperty(u, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &latency, &size) == noErr { latencySeconds = latency }
        return true
    }

    /// Apple's Matrix Reverb, fully wet, fed the same stereo as the renderer and mixed in under it.
    private func setUpRoom(rate: Double, room: SpatialRoom, format: AudioStreamBasicDescription) {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_MatrixReverb,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &desc) else { return }
        var r: AudioUnit?
        guard AudioComponentInstanceNew(component, &r) == noErr, let r else { return }
        var f = format
        var frames = UInt32(capacity)
        // kReverbRoomType_SmallRoom, MediumRoom, LargeHall
        var type: UInt32 = room == .small ? 0 : room == .medium ? 1 : 4
        let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioUnitSetProperty(r, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, size) == noErr,
              AudioUnitSetProperty(r, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &f, size) == noErr else {
            AudioComponentInstanceDispose(r); return
        }
        AudioUnitSetProperty(r, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &frames, 4)
        AudioUnitSetProperty(r, kAudioUnitProperty_ReverbRoomType, kAudioUnitScope_Global, 0, &type, 4)
        var callback = AURenderCallbackStruct(inputProc: { refCon, _, _, _, frames, ioData in
            let me = Unmanaged<SpatialRenderer>.fromOpaque(refCon).takeUnretainedValue()
            guard let ioData, let src = me.input else { return noErr }
            let list = UnsafeMutableAudioBufferListPointer(ioData)
            let n = Int(frames)
            if list.count >= 2, let a = list[0].mData, let b = list[1].mData { memcpy(a, src.0, n * 4); memcpy(b, src.1, n * 4) }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        guard AudioUnitSetProperty(r, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                                   UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr,
              AudioUnitInitialize(r) == noErr else { AudioComponentInstanceDispose(r); return }
        AudioUnitSetParameter(r, AudioUnitParameterID(kReverb2Param_DryWetMix), kAudioUnitScope_Global, 0, 100, 0)
        reverb = r
        // Rooms are felt more than heard: the reflections sit well under the direct sound.
        wet = room == .small ? 0.10 : room == .medium ? 0.14 : 0.18
    }

    /// Renders `frames` of stereo in place. Audio thread.
    @inline(__always)
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        guard ok, let unit else { return }
        var done = 0
        while done < frames {
            let n = min(frames - done, capacity)
            input = (left + done, right + done)
            bufferList[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: outL)
            bufferList[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: outR)
            var flags = AudioUnitRenderActionFlags()
            var ts = AudioTimeStamp()
            ts.mSampleTime = sampleTime
            ts.mFlags = .sampleTimeValid
            guard AudioUnitRender(unit, &flags, &ts, 0, UInt32(n), bufferList.unsafeMutablePointer) == noErr else {
                sampleTime += Double(n); done += n; continue
            }
            var reverbOK = false
            if let reverb {
                reverbList[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: revL)
                reverbList[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: revR)
                var rflags = AudioUnitRenderActionFlags()
                reverbOK = AudioUnitRender(reverb, &rflags, &ts, 0, UInt32(n), reverbList.unsafeMutablePointer) == noErr
            }
            let g = makeup
            if reverbOK {
                let w = wet * g
                for i in 0..<n { left[done + i] = outL[i] * g + revL[i] * w; right[done + i] = outR[i] * g + revR[i] * w }
            } else {
                for i in 0..<n { left[done + i] = outL[i] * g; right[done + i] = outR[i] * g }
            }
            sampleTime += Double(n)
            done += n
        }
    }

    /// Measures how much louder or quieter the renderer makes pink-ish noise, so switching Spatial Audio on
    /// doesn't change the volume (a louder version always sounds "better", which wouldn't be a fair comparison).
    private func calibrate(rate: Double) -> Float {
        let n = 2048, blocks = Int(rate * 0.5) / n + 1
        let l = UnsafeMutablePointer<Float>.allocate(capacity: n), r = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { l.deallocate(); r.deallocate() }
        var seed: UInt32 = 0x1234_5678
        var b0: Float = 0, b1: Float = 0, b2: Float = 0
        var inPower = 0.0, outPower = 0.0
        let saved = makeup
        makeup = 1
        for block in 0..<blocks {
            for i in 0..<n {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let white = Float(Int32(bitPattern: seed)) / Float(Int32.max) * 0.25
                b0 = 0.99765 * b0 + white * 0.0990460; b1 = 0.96300 * b1 + white * 0.2965164; b2 = 0.57000 * b2 + white * 1.0526913
                let pink = (b0 + b1 + b2 + white * 0.1848) * 0.3
                l[i] = pink; r[i] = pink * 0.8
            }
            let before = (0..<n).reduce(0.0) { $0 + Double(l[$1] * l[$1] + r[$1] * r[$1]) }
            render(left: l, right: r, frames: n)
            if block > 2 {   // skip the renderer's start-up
                inPower += before
                outPower += (0..<n).reduce(0.0) { $0 + Double(l[$1] * l[$1] + r[$1] * r[$1]) }
            }
        }
        sampleTime = 0
        makeup = saved
        guard outPower > 1e-9, inPower > 1e-9 else { return 1 }
        return Float(min(max(sqrt(inPower / outPower), 0.25), 4))
    }

    /// For the self-test: renders an impulse on one side and reports the delay and level between the ears.
    func impulseReport(rate: Double, leftOnly: Bool) -> (itdMicroseconds: Double, ildDB: Double, tailMilliseconds: Double) {
        let n = Int(rate)   // one second
        let l = UnsafeMutablePointer<Float>.allocate(capacity: n), r = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { l.deallocate(); r.deallocate() }
        for i in 0..<n { l[i] = 0; r[i] = 0 }
        if leftOnly { l[0] = 1 } else { r[0] = 1 }
        var done = 0
        while done < n { let k = min(1024, n - done); render(left: l + done, right: r + done, frames: k); done += k }
        // Delay between the ears: the lag (within ±1 ms) where the two ear signals line up best.
        let window = min(n, Int(rate * 0.02)), maxLag = Int(rate * 0.001)
        var bestLag = 0, best = -Double.infinity
        for lag in -maxLag...maxLag {
            var sum = 0.0
            for i in 0..<window where i + lag >= 0 && i + lag < window { sum += Double(l[i]) * Double(r[i + lag]) }
            if sum > best { best = sum; bestLag = lag }
        }
        var el = 0.0, er = 0.0
        for i in 0..<window { el += Double(l[i] * l[i]); er += Double(r[i] * r[i]) }
        let al = 0, ar = bestLag
        let energy = (0..<n).map { Double(l[$0] * l[$0] + r[$0] * r[$0]) }
        let total = energy.reduce(0, +)
        var acc = 0.0, tail = 0
        for i in 0..<n { acc += energy[i]; if acc >= total * 0.999 { tail = i; break } }
        sampleTime = 0
        return (Double(ar - al) / rate * 1e6, 10 * log10(max(el, 1e-18) / max(er, 1e-18)), Double(tail) / rate * 1000)
    }
}
