import CoreAudio
import Foundation

/// Lowers the videos and music of other apps while somebody talks with Dora. Her own voice, and the Mac's volume setting, stay as they are.
/// This is the same call macOS makes during a video call; it needs no permission.
final class Hush {
    static let shared = Hush()
    static var wanted: Bool { Store.bool("hush", true) }
    /// Clearly in the background, but still there: about 18 dB down.
    static let level: Float = 0.35
    /// Is somebody talking just now, and is an answer about to come?
    var talking: () -> Bool = { false }, soon: () -> Bool = { false }
    private(set) var on: AudioDeviceID?
    var trace: ((String) -> Void)?
    private var last = Date(), timer: Timer?
    /// Called when a talk starts. The sound comes back by itself when it is over.
    func start() {
        guard Hush.wanted else { return }; last = Date(); lower()
        if timer == nil { timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() } }
    }
    /// A second and a half of quiet is a pause, not the end. While she thinks about a short answer the sound stays low too, so it does not go up and down; in a long job it comes back.
    static func over(quiet s: Double, soon: Bool) -> Bool { s > (soon ? 7 : 1.5) }
    /// In silence the recogniser sometimes guesses a stray "I'"; that is nobody talking.
    static func isTalk(_ t: String) -> Bool { t.filter(\.isLetter).count > 2 }
    private func look() {
        if !Hush.wanted { end(); return }
        if talking() { last = Date() }
        if Hush.over(quiet: Date().timeIntervalSince(last), soon: soon()) { end() } else { lower() }
    }
    /// Said again every time, because a change of microphone or headphones can undo it.
    private func lower() { let d = Hush.speaker; if let o = on, o != d { Hush.set(o, 1, over: 0.2) }; if d != 0 { Hush.set(d, Hush.level, over: 0.3); if on == nil { trace?("other sound down") }; on = d } }
    func end() { if on != nil { trace?("other sound back") }; timer?.invalidate(); timer = nil; if let d = on { Hush.set(d, 1, over: 0.9) }; on = nil }
    private typealias Duck = @convention(c) (AudioDeviceID, Float32, UnsafePointer<AudioTimeStamp>?, Float32) -> OSStatus
    private static let duck: Duck? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "AudioDeviceDuck").map { unsafeBitCast($0, to: Duck.self) }
    @discardableResult static func set(_ d: AudioDeviceID, _ level: Float, over seconds: Float) -> Bool { duck?(d, level, nil, seconds) == noErr }
    /// The loudspeaker or headphones in use.
    static var speaker: AudioDeviceID {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), d = AudioDeviceID(0), n = UInt32(4)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &d); return d
    }
}
