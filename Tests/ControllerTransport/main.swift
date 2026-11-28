import Foundation

var game = Game()
let server = try RoomServer(port: 18765) { method, path, data in
    let reply: Data?
    switch (method, path) {
    case ("POST", "/join"):
        reply = (try? game.join(String(decoding: data, as: UTF8.self))).map { Data($0.uuidString.utf8) }
    case ("POST", "/view"):
        reply = UUID(uuidString: String(decoding: data, as: UTF8.self))
            .flatMap { try? game.playerView($0) }
            .flatMap { try? JSONEncoder().encode($0) }
    case ("POST", "/start"):
        try? game.start(now: Date())
        reply = Data()
    case ("GET", "/"):
        reply = try? JSONEncoder().encode(game.publicView)
    default:
        reply = nil
    }
    return (reply == nil ? 400 : 200, "application/octet-stream", reply ?? Data())
}
server.start { error in fputs(error, stderr); exit(1) }
withExtendedLifetime(server) { dispatchMain() }
