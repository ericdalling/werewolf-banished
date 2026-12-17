import Foundation

let room = HostRoom()
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let command = directory.appendingPathComponent("command")
let snapshot = directory.appendingPathComponent("snapshot.json")
room.open()
try room.roomCode.write(to: directory.appendingPathComponent("room-code"), atomically: true, encoding: .utf8)

let timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
    if let action = try? String(contentsOf: command, encoding: .utf8) {
        try? FileManager.default.removeItem(at: command)
        if action == "start" { room.start() }
        if action == "start-minion" { room.start(minionMode: true) }
        if action == "continue" { room.continueReveal() }
        if action.hasPrefix("opening:"), let revision = Int(action.dropFirst("opening:".count)) {
            room.continueOpening(revision: revision)
        }
        if action == "pause" { room.pause() }
        if action == "resume" { room.resume() }
        if action == "vote" { room.endDiscussion() }
        if action == "approve", let request = room.recoveryRequests.first { room.decideRecovery(request, approve: true) }
        if action == "deny", let request = room.recoveryRequests.first { room.decideRecovery(request, approve: false) }
    }
    do {
        let data = try JSONEncoder().encode(Snapshot(room: room.view, cue: room.cue, disconnectedSeats: room.disconnectedSeats))
        try data.write(to: snapshot, options: .atomic)
    } catch {
        fputs("Could not write playtest snapshot\n", stderr)
        exit(1)
    }
}
withExtendedLifetime(timer) { RunLoop.main.run() }

struct Snapshot: Encodable {
    let room: PublicView
    let cue: String
    let disconnectedSeats: Set<Int>
}
