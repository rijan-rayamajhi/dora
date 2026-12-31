import AVFoundation
import CoreAudio

/// Keeps hearing while one microphone engine takes over from the other. macOS stops an ordinary engine as soon as the echo-cancelling one starts,
/// which left her deaf for about 1.7 seconds. Reading the microphone device itself goes on through that.
final class Bridge {
    private var device = AudioDeviceID(0), proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "bridge", qos: .userInteractive)

    init?(_ take: @escaping (AVAudioPCMBuffer) -> Void) {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), n = UInt32(4)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &device) == noErr, device != 0 else { return nil }
        var f = AudioStreamBasicDescription(); n = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &n, &f) == noErr, f.mSampleRate > 0, f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32,
              let one = AVAudioFormat(standardFormatWithSampleRate: f.mSampleRate, channels: 1) else { return nil }
        let ok = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in
            // Only the first channel of the first stream: all channels of a microphone carry the same voice.
            guard let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).first, let from = b.mData?.assumingMemoryBound(to: Float.self), b.mNumberChannels > 0 else { return }
            let step = Int(b.mNumberChannels), count = Int(b.mDataByteSize) / 4 / step
            guard count > 0, let c = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: AVAudioFrameCount(count)) else { return }
            c.frameLength = AVAudioFrameCount(count); for i in 0..<count { c.floatChannelData![0][i] = from[i * step] }
            take(c)
        }
        guard ok == noErr, let proc else { return nil }
        guard AudioDeviceStart(device, proc) == noErr else { AudioDeviceDestroyIOProcID(device, proc); return nil }
    }
    /// After this nothing more arrives.
    func stop() { if let p = proc { AudioDeviceStop(device, p); AudioDeviceDestroyIOProcID(device, p); proc = nil; queue.sync {} } }
    deinit { stop() }
}
