// clench-sim: type fake band events and watch the whole chain react, no hardware needed.
//
//   swift run clench-sim
//   > L 2        left band reported 2 clenches
//   > R 1        right band reported 1 clench
//   > LR 2       both bands, 2 clenches each, at the same moment
//   > quit
//
// Set ANTHROPIC_API_KEY to talk to Claude; otherwise the mock agent answers.
import ClenchCore
import Foundation

let agent: Agent
if let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.isEmpty {
    agent = ClaudeAPIAgent(apiKey: key)
    print("Agent: Claude API")
} else {
    agent = MockAgent()
    print("Agent: mock (set ANTHROPIC_API_KEY to use Claude)")
}

var fusion = GestureFusion()
var machine = CommandStateMachine()
let start = Date()
func now() -> TimeInterval { Date().timeIntervalSince(start) }

func apply(_ actions: [Action]) async {
    for a in actions {
        switch a {
        case .run(let cmd):
            print("  command: \(cmd)")
            do { print("  agent says: \(try await agent.reply(to: AgentRequest(command: cmd)))") }
            catch { print("  agent error: \(error)") }
        case .setMode(let m): print("  mode -> \(m)")
        case .earcon(let e): print("  (sound: \(e))")
        case .pauseAudio: print("  audio paused")
        case .resumeAudio: print("  audio resumed")
        case .muteMic(let m): print("  mic muted: \(m)")
        case .askToConfirm: print("  needs a second go-ahead to confirm")
        }
    }
}

func handle(_ outs: [GestureFusion.Output]) async {
    for o in outs {
        switch o {
        case .ambiguous: print("  ambiguous: both hands moved with different counts, ignored")
        case .gesture(let g):
            print("gesture: \(g.hand) x\(g.count)")
            await apply(machine.handle(g, at: now()))
        }
    }
}

print("Type: L n | R n | LR n | quit   (n = 1...3). Start with LR 2 to turn command mode on.")
while let line = readLine() {
    let parts = line.split(separator: " ").map(String.init)
    if parts.first == "quit" { break }
    guard parts.count == 2, let n = Int(parts[1]), (1...3).contains(n) else { print("?"); continue }
    let t = now()
    switch parts[0].uppercased() {
    case "L": await handle(fusion.ingest(BandEvent(side: .left, count: n, ageMs: 700), at: t))
    case "R": await handle(fusion.ingest(BandEvent(side: .right, count: n, ageMs: 700), at: t))
    case "LR":
        await handle(fusion.ingest(BandEvent(side: .left, count: n, ageMs: 700), at: t))
        await handle(fusion.ingest(BandEvent(side: .right, count: n, ageMs: 720), at: t + 0.02))
    default: print("?"); continue
    }
    try? await Task.sleep(nanoseconds: 300_000_000)
    await handle(fusion.poll(at: now()))
    await apply(machine.tick(at: now()))
}
