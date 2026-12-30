import Foundation
import MLX
import MLXAudioSTT
import MLXAudioTTS
import MLXAudioVAD

// Dora's voice box. Reads one JSON request per line, {"id":1,"voice":"bubbly","text":"…","nepali":false},
// and answers with a line "id sampleCount\n" followed by 24 kHz 16-bit sound. It works from local files only.
struct Ask: Decodable { let id: Int, voice: String, text: String, nepali: Bool, steps: Int?, speed: Float? }
struct Recipe: Decodable { let transcript: String, codes: [[Int32]] }

let out = FileHandle(fileDescriptor: dup(1)); dup2(2, 1) // library chatter must not mix with the sound
// `EdithVoice hear folder turnFolder`: Dora's ear for Nepali and English mixed, and her sense for a finished sentence. "-" leaves the ear out.
// A line "id sampleCount\n" and 16 kHz 32-bit samples come in, one JSON line {"id":1,"text":"…","turn":0.97} goes out; turn is how sure she is that the speaker has finished.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "hear" {
    Memory.cacheLimit = 128 << 20
    let ear = CommandLine.arguments[2] == "-" ? nil : try ParakeetModel.fromDirectory(URL(fileURLWithPath: CommandLine.arguments[2])), from = FileHandle(fileDescriptor: 0)
    let sense = CommandLine.arguments.count > 3 ? try? SmartTurnModel.fromModelDirectory(URL(fileURLWithPath: CommandLine.arguments[3])) : nil
    func done(_ s: [Float]) -> Double { autoreleasepool { (try? sense?.predictEndpoint(MLXArray(Array(s.suffix(128000))), sampleRate: 16000, threshold: 0.5)).map { Double($0.probability) } ?? -1 } }
    func hear(_ s: [Float]) -> String { guard let ear else { return "" }; return autoreleasepool { ear.generate(audio: MLXArray(s), generationParameters: ear.defaultGenerationParameters).text } }
    func tell(_ id: Int, _ t: String, _ turn: Double = -1) { if var d = try? JSONSerialization.data(withJSONObject: ["id": id, "text": t, "turn": turn] as [String: Any]) { d.append(10); do { try out.write(contentsOf: d) } catch { exit(0) } } }
    _ = hear([Float](repeating: 0, count: 16000)); _ = done([Float](repeating: 0, count: 16000)); tell(0, "") // ready
    var b = Data(); func more() -> Bool { let d = from.availableData; b.append(d); return !d.isEmpty }
    while true {
        while b.firstIndex(of: 10) == nil { if !more() { exit(0) } }
        let n = b.firstIndex(of: 10)!, f = String(decoding: b[b.startIndex..<n], as: UTF8.self).split(separator: " ").compactMap { Int($0) }; b = Data(b[(n + 1)...])
        guard f.count == 2, f[1] > 0, f[1] <= 16000 * 40 else { exit(1) }
        while b.count < f[1] * 4 { if !more() { exit(0) } }
        let s = b.prefix(f[1] * 4).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }; b = Data(b.dropFirst(f[1] * 4)); let turn = done(s); tell(f[0], hear(s), turn)
    }
}
let here = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
func answer(_ id: Int, _ s: [Float]) {
    var d = Data("\(id) \(s.count)\n".utf8); d.reserveCapacity(d.count + s.count * 2)
    for v in s { withUnsafeBytes(of: Int16(max(-1, min(1, v)) * 32767).littleEndian) { d.append(contentsOf: $0) } }
    do { try out.write(contentsOf: d) } catch { exit(0) }
}
let recipes = try JSONDecoder().decode([String: Recipe].self, from: Data(contentsOf: here.appendingPathComponent("voices.json")))
Memory.cacheLimit = 256 << 20
let model = try await OmniVoiceModel.fromPretrained("mlx-community/OmniVoice-bf16")
let prompts = recipes.mapValues { r in OmniVoiceVoicePrompt(codes: MLXArray(r.codes.flatMap { $0 }, [r.codes.count, r.codes[0].count]).transposed(), transcript: r.transcript) }
answer(0, []) // ready
while let line = readLine() {
    guard let a = try? JSONDecoder().decode(Ask.self, from: Data(line.utf8)), let p = prompts[a.voice] ?? prompts[String(a.voice.split(separator: "-").first ?? "")] ?? prompts.values.first else { continue }
    do { answer(a.id, try await model.generateSamples(text: a.text, language: a.nepali ? "ne" : "en", parameters: .init(numStep: a.steps ?? 24, speed: a.speed ?? 1.0), voiceClonePrompt: p)) }
    catch { FileHandle.standardError.write(Data("voice: \(error)\n".utf8)); answer(a.id, []) }
}
