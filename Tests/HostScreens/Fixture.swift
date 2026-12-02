
// App entry point compiled only in the simulator capture job.
@main
struct StorybookCaptureApp: App {
    @StateObject private var host = HostRoom()

    var body: some Scene {
        WindowGroup {
            HostView(host: host)
                .task { host.captureFixture(dawn: CommandLine.arguments.contains("dawn")) }
        }
    }
}

extension HostRoom {
    // Feed the actual room routes and host controls without a simulator network dependency.
    fileprivate func captureFixture(dawn: Bool) {
        let destination = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("screen-ready")
        do {
            refreshAddress()
            if joinURL == nil { joinURL = URL(string: "http://192.168.1.10:8765/?room=\(roomCode)") }
            let names = ["Alexandria Montgomery-Sutherland", "Jordan", "Jamie", "Lee", "Morgan", "Riley"]
            let tokens = try names.map { name -> String in
                let player: [String: String] = try fixtureRequest("join", ["name": name, "roomCode": roomCode])
                guard let token = player["token"] else { throw GameError.unavailable }
                return token
            }
            start()
            let reveal = view.revision
            for token in tokens {
                let _: PlayerView = try fixtureRequest("action", ["token": token, "revision": reveal])
            }
            for _ in 0...names.count { continueOpening(revision: view.revision) }
            guard view.phase == .firstChoice else { throw GameError.unavailable }
            if dawn {
                let revision = view.revision
                let players: [PlayerView] = try tokens.map { try fixtureRequest("view", ["token": $0]) }
                let nominee = players.first { $0.role == .werewolf }?.id
                let victim = players.last { $0.role == .loyalist }?.id
                for (token, player) in zip(tokens, players) {
                    let pick = (player.role == .werewolf ? victim : player.role == .loyalist ? nominee : nil) ?? 0
                    let body: [String: Any] = ["token": token, "revision": revision, "target": pick]
                    let _: PlayerView = try fixtureRequest("night-pick", body)
                    let _: PlayerView = try fixtureRequest("action", body)
                }
                advance()
                guard view.phase == .announcement else { throw GameError.unavailable }
            }
            try "ready".write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            try? "error: \(error)".write(to: destination, atomically: true, encoding: .utf8)
        }
    }

    private func fixtureRequest<T: Decodable>(_ path: String, _ body: [String: Any]) throws -> T {
        let (status, _, data) = route("POST", "/api/\(path)", try JSONSerialization.data(withJSONObject: body))
        guard status == 200 else { throw GameError.unavailable }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(T.self, from: data)
    }
}
