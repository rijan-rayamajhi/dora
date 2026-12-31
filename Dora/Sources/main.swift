import AppKit

setlinebuf(stdout)
// Only Dora herself may start her hands. Otherwise any program could click and type with her permissions.
if CommandLine.arguments.contains("--hands") { guard Mac.startedByDora else { print("Only Dora can start this."); exit(1) }; Hands().run() }
let args = testArgs
#if TESTS
if args.contains("--fetch-voice") { Checks.fetchVoice() }
if let i = args.firstIndex(of: "--long") { Checks.long(args.count > i + 1 ? Int(args[i + 1]) ?? 1000 : 1000) }
if let i = args.firstIndex(of: "--scroll"), args.count > i + 1 { Checks.scroll(args[i + 1]) }
if let i = args.firstIndex(of: "--mic") { Checks.mic(args.count > i + 1 ? Int(args[i + 1]) ?? 0 : 0) }
if args.contains("--switchover") { Checks.switchover() }
if let i = args.firstIndex(of: "--speed"), args.count > i + 1 { Checks.speed(args[i + 1]) }
if let i = args.firstIndex(of: "--type"), args.count > i + 1 { Checks.typing(args[i + 1]) }
if let i = args.firstIndex(of: "--voices"), args.count > i + 2 { Checks.voices(Int(args[i + 1]) ?? 7, Array(args[(i + 2)...])) }
if args.contains("--draft") { Brain.draft { print($0); exit(0) }; RunLoop.main.run() }
if let i = args.firstIndex(of: "--tones") { Checks.tones(Array(args[(i + 1)...])) }
if args.contains("--check-talk") { Checks.talk() }
if args.contains("--check-policy") { Checks.policy() }
if let i = args.firstIndex(of: "--ask"), args.count > i + 2 { Checks.ask(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--hear"), args.count > i + 1 { Checks.hear(args[i + 1]) }
if let i = args.firstIndex(of: "--pauses"), args.count > i + 1 { Checks.pauses(args[i + 1]) }
if let i = args.firstIndex(of: "--do"), args.count > i + 1 { Checks.really(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--human") { Checks.human(args.count > i + 1 ? Double(args[i + 1]) ?? 20 : 20) }
if let i = args.firstIndex(of: "--fake-human") { Checks.fake(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--duck"), args.count > i + 2 { Checks.duck(args[i + 1], args[i + 2]) }
if let i = args.firstIndex(of: "--duck-as"), args.count > i + 1 { Checks.duckAs(args[i + 1]) }
if let i = args.firstIndex(of: "--lines"), args.count > i + 2 { Checks.lines(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--hand") { Checks.hand(Array(args[(i + 1)...])) }
if args.contains("--box") { Checks.box() }
if let i = args.firstIndex(of: "--job"), args.count > i + 1 { Checks.job(["do": "start", "title": "a test", "task": args[i + 1]]) }
if let i = args.firstIndex(of: "--watch"), args.count > i + 1 { Checks.job(["do": "watch", "session": args[i + 1]]) }
if let i = args.firstIndex(of: "--understand"), args.count > i + 1 { Checks.understand(Int(args[i + 1]) ?? 0) }
if let i = args.firstIndex(of: "--instead"), args.count > i + 1 { Checks.instead(Int(args[i + 1]) ?? 0) }
if let i = args.firstIndex(of: "--when"), args.count > i + 1 { Checks.when(Int(args[i + 1]) ?? 0) }
if let i = args.firstIndex(of: "--ask-two"), args.count > i + 3 { Checks.askTwo(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--listen"), args.count > i + 1 { Checks.listen(Array(args[(i + 1)...])) }
if let i = args.firstIndex(of: "--say"), args.count > i + 1 { Checks.say(args[i + 1], args.count > i + 2 ? args[i + 2] : nil) }
if let i = args.firstIndex(of: "--wake-bench"), args.count > i + 1 { Checks.wakeBench(args[i + 1]) }
#endif
// Only one Dora at a time.
if !args.contains(where: ["--snapshot", "--rehearse", "--echo", "--setup-snapshot", "--settings-snapshot", "--teach", "--as-new"].contains), let other = [Hands.me, Before.app].flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:)).first(where: { $0 != .current }) { other.activate(); exit(0) }
#if !TESTS
Before.moveIn()
#endif
let app = NSApplication.shared, delegate = App()
app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
