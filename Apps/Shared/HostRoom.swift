import AVFoundation
import Darwin
import Foundation
import SwiftUI

final class HostRoom: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var view: PublicView
    @Published private(set) var error: String?
    @Published private(set) var cue = ""
    @Published private(set) var joinURL: URL?
    let roomCode = String(Int.random(in: 1000...9999))

    struct RecoveryRequest: Identifiable {
        let id: UUID
        let seat: Int
    }
    @Published private(set) var recoveryRequests: [RecoveryRequest] = []
    private var recoveryResults: [UUID: String] = [:]
    private var game = Game()
    @Published private(set) var disconnectedSeats: Set<Int> = []
    private var lastSeen: [Int: Date] = [:]

    var canPause: Bool { game.canPause }
    func canExcuse(_ id: Int) -> Bool { disconnectedSeats.contains(id) && game.hasMissingAction(for: id) }

    func decideRecovery(_ request: RecoveryRequest, approve: Bool) {
        guard recoveryRequests.contains(where: { $0.id == request.id }) else { return }
        recoveryRequests.removeAll { $0.id == request.id }
        if approve, let token = try? game.replaceCredential(for: request.seat) {
            recoveryResults[request.id] = token.uuidString
            // Invalidate other pending requests for this seat.
            for other in recoveryRequests where other.seat == request.seat {
                recoveryResults[other.id] = "denied"
            }
            recoveryRequests.removeAll { $0.seat == request.seat }
        } else { recoveryResults[request.id] = "denied" }
    }
    private var server: RoomServer?
    private let narrator = AVSpeechSynthesizer()
    private var narration: (AVSpeechUtterance, Int)?
    private var lastPhase = Phase.lobby
    private var timer: Timer?
    private let port: UInt16 = 8765

    override init() {
        view = game.publicView
        super.init()
        narrator.delegate = self
    }

    func open() {
        guard server == nil else { return }
        do {
            let roomServer = try RoomServer(port: port) { [weak self] method, path, data in
                self?.route(method, path, data) ?? (404, "text/plain", Data())
            }
            roomServer.start { [weak self] in self?.error = $0 }
            server = roomServer
            refreshAddress()
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                self?.advance()
            }
        } catch { self.error = error.localizedDescription }
    }

    deinit { timer?.invalidate() }

    func refreshAddress() {
        joinURL = Self.localIP.flatMap { URL(string: "http://\($0):\(port)/?room=\(roomCode)") }
    }

    private static var localIP: String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let start = addresses else { return nil }
        defer { freeifaddrs(start) }
        for item in sequence(first: start, next: { $0.pointee.ifa_next }) {
            let address = item.pointee
            guard let socket = address.ifa_addr, socket.pointee.sa_family == UInt8(AF_INET),
                  address.ifa_flags & UInt32(IFF_UP) != 0,
                  address.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  String(cString: address.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }

    func start() { perform { try game.start(now: Date()) } }
    func lobby() { perform { try game.returnToLobby(now: Date()); recoveryRequests.removeAll(); recoveryResults.removeAll(); lastSeen.removeAll() } }
    func excuseMissingAction(_ id: Int) {
        if canExcuse(id) { perform { try game.excuseMissingAction(for: id) } }
    }
    func continueReveal() { perform { try game.narrationFinished(revision: game.revision, now: Date()) } }
    func continueOpening(revision: Int) {
        perform { try game.continueOpening(revision: revision, now: Date()) }
    }
    func endDiscussion() { perform { try game.endDiscussion(now: Date()) } }
    func pause() { perform { try game.pause(now: Date()) } }
    func resume() { perform { try game.resume(now: Date()) } }

    private func perform(_ action: () throws -> Void) {
        do { try action(); error = nil; publish() }
        catch { self.error = "That action isn’t available right now." }
    }

    private func advance() {
        if joinURL == nil { refreshAddress() }
        let now = Date()
        let offline = Set(view.seats.compactMap { seat in
            lastSeen[seat.id].map { now.timeIntervalSince($0) >= 6 } == true ? seat.id : nil
        })
        if offline != disconnectedSeats { disconnectedSeats = offline }
        game.tick(now: now)
        publish()
    }

    private func publish() {
        let latest = game.publicView
        view = latest
        guard latest.phase != lastPhase else { return }
        lastPhase = latest.phase
        switch latest.phase {
        case .openingRoundtable: speak(Game.openingInvitation)
        case .announcement, .discussion:
            let outcome = latest.victim.map { "\(playerName($0)) was eliminated overnight." } ?? "Everyone survived the night."
            let prompt = latest.speaker.map {
                "\(playerName($0)), would you like to open? You can share, ask a question, or pass."
            } ?? "The floor is open. Share what you noticed, ask a question, or listen."
            speak("\(outcome) \(prompt)")
        case .firstChoice: speak("Read your private instructions. Choose on your phone, then lock in.")
        case .ballot: speak("Cast your private banishment vote. The player with the most votes is banished. A tie goes to a runoff.")
        case .runoff: speak("The vote tied. Vote among the tied players. If it ties again, nobody is banished.")
        case .result:
            let result = latest.banished.map { "\(name($0)) was banished. They were \(latest.allegiance == .werewolves ? "a Werewolf" : "a Loyalist")." }
                ?? (latest.winner != nil ? latest.victim.map { "\(playerName($0)) was eliminated overnight." } : nil)
                ?? "Nobody was banished."
            let winner = latest.winner.map { $0 == .werewolves ? " The Werewolves win." : " The Loyalists win." } ?? ""
            speak(result + winner)
        case .finished: break
        default: cue = ""
        }
    }

    func name(_ id: Int) -> String {
        view.seats.first(where: { $0.id == id }).map { "\($0.name) · \($0.id)" } ?? ""
    }

    private func playerName(_ id: Int) -> String {
        view.seats.first(where: { $0.id == id })?.name ?? ""
    }

    private func speak(_ text: String, advance: Bool = false) {
        cue = text
        let utterance = AVSpeechUtterance(string: text)
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let candidates = voices.map { voice in
            let quality: NarrationVoicePreference.Quality
            switch voice.quality {
            case .premium: quality = .premium
            case .enhanced: quality = .enhanced
            default: quality = .basic
            }
            return NarrationVoicePreference.Candidate(
                identifier: voice.identifier, language: voice.language, quality: quality
            )
        }
        if let index = NarrationVoicePreference.preferredIndex(in: candidates) {
            utterance.voice = voices[index]
        }
        if advance {
            let revision = view.revision
            narration = (utterance, revision)
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                self?.finishNarration(revision: revision)
            }
        }
        narrator.stopSpeaking(at: .immediate)
        narrator.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let (current, revision) = self.narration, current === utterance else { return }
            self.finishNarration(revision: revision)
        }
    }

    private func finishNarration(revision: Int) {
        guard narration?.1 == revision else { return }
        narration = nil
        perform { try game.narrationFinished(revision: revision, now: Date()) }
    }

    private struct Input: Decodable {
        let token: UUID?
        let roomCode: String?
        let name: String?
        let revision: Int?
        let target: Int?
        let seat: Int?
        let recoveryID: UUID?
    }

    private func route(_ method: String, _ path: String, _ body: Data) -> (Int, String, Data) {
        let resource = path.split(separator: "?").first.map(String.init) ?? "/"
        if method == "GET" {
            let files = [
                "/": ("index.html", "text/html; charset=utf-8"),
                "/assets/controller.js": ("assets/controller.js", "text/javascript; charset=utf-8"),
                "/assets/controller.css": ("assets/controller.css", "text/css; charset=utf-8")
            ]
            let storyArt = ["village-scenes", "roles-and-clues", "village-portraits-01-10", "village-portraits-11-20"]
            let artFiles = Dictionary(uniqueKeysWithValues: storyArt.map {
                ("/art/\($0).webp", ("art/\($0).webp", "image/webp"))
            })
            if let (file, mime) = files[resource] ?? artFiles[resource], let root = Bundle.main.resourceURL,
               let data = try? Data(contentsOf: root.appendingPathComponent("ControllerWeb").appendingPathComponent(file)) {
                return (200, mime, data)
            }
            return (404, "text/plain", Data())
        }
        do {
            guard method == "POST" else { throw GameError.unavailable }
            let input = try JSONDecoder().decode(Input.self, from: body)
            if resource == "/api/join" {
                guard input.roomCode == roomCode, let name = input.name else { throw GameError.invalidName }
                let token = try game.join(name)
                lastSeen[try game.playerView(token).id] = Date()
                publish()
                return json(["token": token.uuidString])
            }
            if resource == "/api/recovery-seats" {
                guard input.roomCode == roomCode else { throw GameError.unavailable }
                return json(game.publicView.seats.map { ["id": String($0.id), "name": $0.name] })
            }
            if resource == "/api/recovery-request" {
                guard input.roomCode == roomCode, let seat = input.seat,
                      game.publicView.seats.contains(where: { $0.id == seat }),
                      recoveryRequests.count < 40 else { throw GameError.unavailable }
                let id = UUID()
                recoveryRequests.append(RecoveryRequest(id: id, seat: seat))
                return json(["id": id.uuidString])
            }
            if resource == "/api/recovery-status" {
                guard let id = input.recoveryID else { throw GameError.unavailable }
                if let result = recoveryResults[id] {
                    return json(result == "denied" ? ["status": "denied"] : ["status": "approved", "token": result])
                }
                guard recoveryRequests.contains(where: { $0.id == id }) else { throw GameError.unavailable }
                return json(["status": "pending"])
            }
            guard let token = input.token else { throw GameError.unavailable }
            let now = Date()
            if resource != "/api/view" {
                guard let revision = input.revision else { throw GameError.unavailable }
                switch resource {
                case "/api/action":
                    if let target = input.target { try game.submit(token, revision: revision, target: target, now: now) }
                    else { try game.acknowledge(token, revision: revision, now: now) }
                case "/api/night-pick":
                    guard let target = input.target else { throw GameError.invalidTarget }
                    try game.selectNight(token, revision: revision, target: target)
                case "/api/look-closer": try game.lookCloser(token, revision: revision)
                case "/api/pass-invitation": try game.passInvitation(token, revision: revision, now: now)
                default: throw GameError.unavailable
                }
                publish()
            }
            let player = try game.playerView(token)
            lastSeen[player.id] = now
            return json(player)
        } catch {
            let message = resource == "/api/join" ? "Check the room code and name. The lobby may be closed or full." :
                resource == "/api/view" ? "Seat unavailable. Rejoin from the host screen." : "This action is no longer available."
            return json(["error": message], code: 400)
        }
    }

    private func json<T: Encodable>(_ value: T, code: Int = 200) -> (Int, String, Data) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        guard let data = try? encoder.encode(value) else { return (500, "application/json", Data("{}".utf8)) }
        return (code, "application/json", data)
    }
}
