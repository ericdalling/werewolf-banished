import Foundation

public enum Role: String, Codable {
    case werewolf, decoy, loyalist, protector, holdout

    public var isWerewolf: Bool { self == .werewolf || self == .decoy }
}

public enum Phase: String, Codable {
    case lobby, reveal, introductions, openingRoundtable, suspicion, firstChoice, finalChoice, speaker, announcement, discussion
    case ballot, runoff, result, finished
}

public enum Allegiance: String, Codable {
    case werewolves, loyalists
}

public enum GameError: Error {
    case unavailable, invalidName, invalidCount, invalidTarget, stale, alreadySubmitted
}

public struct Seat: Codable {
    public let id: Int
    public let name: String
    public fileprivate(set) var alive = true
    public fileprivate(set) var character: VillageCharacter?
}

public struct Tally: Codable, Equatable {
    public let id: Int
    public let count: Int
}

public struct PublicView: Codable {
    public let phase: Phase
    public let revision: Int
    public let round: Int
    public let seats: [Seat]
    public let deadline: Date?
    public let paused: Bool
    public let readyCount: Int
    public let introductionIndex: Int?
    public let suspicion: [Tally]
    public let votes: [Tally]
    public let speaker: Int?
    public let victim: Int?
    public let banished: Int?
    public let allegiance: Allegiance?
    public let winner: Allegiance?
    public let roles: [Int: Role]?
}

public struct PlayerView: Codable {
    public let room: PublicView
    public let id: Int
    public let role: Role?
    public let canAct: Bool
    public let targets: [Int]
    public let submitted: Bool
    public let choice: Int?
    public let pack: [Int]
    public let firstPicks: [Int: Int]
    public let ready: Bool
    public let clue: OpeningClue?
}

public struct Game {
    public private(set) var phase = Phase.lobby
    public private(set) var revision = 0
    public private(set) var deadline: Date?
    private var seats: [Seat] = []
    private var credentials: [UUID: Int] = [:]
    private var roles: [Int: Role] = [:]
    private var actions: [Phase: [Int: Int]] = [:]
    private var ready: Set<Int> = []
    private var revealRevision: Int?
    private var introductionIndex: Int?
    private var openingClues: [Int: OpeningClue] = [:]

    public static let openingInvitation = "What did you notice? Share if you’d like, ask a question, or listen."
    private var shields: [Int: Int] = [:]
    private var holdoutSpent = false
    private var holdoutBanished = false
    private var decoySpent = false
    private var pendingDecoy = false
    private var runoff: [Int] = []
    private var round = 0
    private var suspicion: [Tally] = []
    private var votes: [Tally] = []
    private var speaker: Int?
    private var victim: Int?
    private var banished: Int?
    private var allegiance: Allegiance?
    private var winner: Allegiance?
    private var pausedRemaining: TimeInterval?
    private let chooseIndex: (Int) -> Int
    private let timedActions: Bool

    public init(timedActions: Bool = false) {
        self.timedActions = timedActions
        chooseIndex = { Int.random(in: 0..<$0) }
    }
    init(chooseIndex: @escaping (Int) -> Int, timedActions: Bool = true) {
        self.chooseIndex = chooseIndex
        self.timedActions = timedActions
    }

    public static func roles(for count: Int) throws -> [Role] {
        if count == 4 { return [.werewolf, .loyalist, .loyalist, .loyalist] }
        guard (6...20).contains(count) else { throw GameError.invalidCount }
        var result = Array(repeating: Role.werewolf, count: count / 4)
        if count >= 16 { result[0] = .decoy }
        result += Array(repeating: .protector, count: count >= 16 ? 2 : 1)
        if count >= 12 { result.append(.holdout) }
        return result + Array(repeating: .loyalist, count: count - result.count)
    }

    public mutating func join(_ name: String) throws -> UUID {
        guard phase == .lobby, seats.count < 20 else { throw GameError.unavailable }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 40 else { throw GameError.invalidName }
        let id = seats.count + 1
        let token = UUID()
        seats.append(Seat(id: id, name: name))
        credentials[token] = id
        return token
    }

    public mutating func replaceCredential(for id: Int) throws -> UUID {
        guard seats.contains(where: { $0.id == id }) else { throw GameError.unavailable }
        credentials = credentials.filter { $0.value != id }
        let token = UUID()
        credentials[token] = id
        return token
    }

    public mutating func start(now: Date) throws {
        guard phase == .lobby || phase == .finished else { throw GameError.unavailable }
        let deck = try Self.roles(for: seats.count).shuffled()
        roles = Dictionary(uniqueKeysWithValues: zip(seats.map(\.id), deck))
        let characters = VillageCharacter.deck.shuffled()
        for index in seats.indices {
            seats[index].alive = true
            seats[index].character = characters[index]
        }
        let observers = seats.map(\.id).filter { roles[$0]?.isWerewolf == false }
        openingClues = Dictionary(uniqueKeysWithValues: zip(observers, OpeningClue.deck.shuffled()))
        introductionIndex = nil
        ready.removeAll()
        shields.removeAll()
        holdoutSpent = false
        holdoutBanished = false
        decoySpent = false
        winner = nil
        round = 1
        resetRound()
        transition(.reveal, now: now)
        revealRevision = revision
    }

    public mutating func returnToLobby(now: Date) throws {
        guard phase == .finished else { throw GameError.unavailable }
        seats.removeAll()
        credentials.removeAll()
        roles.removeAll()
        openingClues.removeAll()
        introductionIndex = nil
        revealRevision = nil
        ready.removeAll()
        winner = nil
        round = 0
        resetRound()
        transition(.lobby, now: now)
    }

    public mutating func acknowledge(_ token: UUID, revision: Int, now: Date) throws {
        guard revealRevision == revision else { throw GameError.stale }
        guard let id = credentials[token] else { throw GameError.unavailable }
        if ready.contains(id) { return }
        guard phase == .reveal else { throw GameError.unavailable }
        ready.insert(id)
        if ready.count == seats.count {
            introductionIndex = 0
            transition(.introductions, now: now)
        }
    }

    public mutating func continueOpening(revision: Int, now: Date) throws {
        guard revision == self.revision else { throw GameError.stale }
        switch phase {
        case .introductions:
            guard let index = introductionIndex else { throw GameError.unavailable }
            if index + 1 < seats.count {
                introductionIndex = index + 1
                transition(.introductions, now: now)
            } else {
                introductionIndex = nil
                transition(.openingRoundtable, now: now)
            }
        case .openingRoundtable:
            transition(timedActions ? .suspicion : .firstChoice, now: now, seconds: timedActions ? 8 : 10)
        default: throw GameError.unavailable
        }
    }

    public mutating func submit(_ token: UUID, revision: Int, target: Int, now: Date) throws {
        guard self.revision == revision else { throw GameError.stale }
        guard pausedRemaining == nil, (!timedActions || deadline.map { now < $0 } == true),
              let id = credentials[token] else { throw GameError.unavailable }
        if let previous = actions[phase]?[id] {
            guard previous == target else { throw GameError.alreadySubmitted }
            return
        }
        guard targets(for: id).contains(target) else { throw GameError.invalidTarget }
        actions[phase, default: [:]][id] = target
        if phase == .ballot, !living.contains(id) { holdoutSpent = true }
    }

    public mutating func pause(now: Date) throws {
        guard let deadline, pausedRemaining == nil else { throw GameError.unavailable }
        pausedRemaining = max(0, deadline.timeIntervalSince(now))
        self.deadline = nil
    }

    public mutating func resume(now: Date) throws {
        guard let pausedRemaining else { throw GameError.unavailable }
        deadline = now.addingTimeInterval(pausedRemaining)
        self.pausedRemaining = nil
    }

    // Call after the moderator has finished the matching spoken cue.
    public mutating func narrationFinished(revision: Int, now: Date) throws {
        guard revision == self.revision else { throw GameError.stale }
        switch phase {
        case .announcement:
            if pendingDecoy { decoySpent = true }
            transition(.discussion, now: now, seconds: discussionSeconds)
        case .result:
            if winner != nil { transition(.finished, now: now) }
            else {
                round += 1
                resetRound()
                transition(timedActions ? .suspicion : .firstChoice, now: now, seconds: timedActions ? 8 : 10)
            }
        default: throw GameError.unavailable
        }
    }

    public mutating func tick(now: Date) {
        guard pausedRemaining == nil else { return }
        if timedActions {
            guard let deadline, deadline <= now else { return }
        } else {
            guard [.suspicion, .firstChoice, .finalChoice, .speaker, .ballot, .runoff].contains(phase) else { return }
            guard living.allSatisfy({ targets(for: $0).isEmpty || actions[phase]?[$0] != nil }) else { return }
        }
        advancePhase(now: now)
    }

    public mutating func excuseMissingAction(for id: Int) throws {
        guard !timedActions, living.contains(id), targets(for: id).contains(0), actions[phase]?[id] == nil else { throw GameError.unavailable }
        actions[phase, default: [:]][id] = 0
    }

    public mutating func endDiscussion(now: Date) throws {
        guard phase == .discussion, pausedRemaining == nil else { throw GameError.unavailable }
        transition(.ballot, now: now, seconds: ballotSeconds)
    }

    private mutating func advancePhase(now: Date) {
        switch phase {
        case .suspicion:
            if !timedActions { transition(.speaker, now: now, seconds: 10) }
            else if seats.count == 4 && round == 1 { announce(now: now, attack: false) }
            else { transition(.firstChoice, now: now, seconds: 10) }
        case .firstChoice: transition(.finalChoice, now: now, seconds: 12)
        case .finalChoice: transition(timedActions ? .speaker : .suspicion, now: now, seconds: timedActions ? 10 : 8)
        case .speaker: announce(now: now, attack: true)
        case .discussion: transition(.ballot, now: now, seconds: ballotSeconds)
        case .ballot, .runoff: resolveBallot(now: now)
        default: break
        }
    }

    public var publicView: PublicView {
        PublicView(phase: phase, revision: revision, round: round, seats: seats,
                   deadline: deadline, paused: pausedRemaining != nil, readyCount: ready.count, introductionIndex: introductionIndex,
                   suspicion: suspicion, votes: votes, speaker: speaker, victim: victim,
                   banished: banished, allegiance: allegiance, winner: winner,
                   roles: phase == .finished ? roles : nil)
    }

    public func playerView(_ token: UUID) throws -> PlayerView {
        guard let id = credentials[token] else { throw GameError.unavailable }
        let pack = living.contains(id) && roles[id]?.isWerewolf == true ? living.filter { roles[$0]?.isWerewolf == true } : []
        let options = targets(for: id)
        let choice = actions[phase]?[id]
        let hideRole = (phase == .reveal && ready.contains(id)) || phase == .introductions || phase == .openingRoundtable
        return PlayerView(room: publicView, id: id, role: hideRole ? nil : roles[id],
                          canAct: pausedRemaining == nil && (phase == .reveal ? !ready.contains(id) : choice == nil && !options.isEmpty),
                          targets: options, submitted: phase == .reveal ? ready.contains(id) : choice != nil,
                          choice: choice, pack: hideRole ? [] : pack.filter { $0 != id },
                          firstPicks: phase == .finalChoice ? (actions[.firstChoice] ?? [:]).filter { pack.contains($0.key) } : [:],
                          ready: ready.contains(id), clue: phase == .openingRoundtable ? openingClues[id] : nil)
    }

    private var living: [Int] { seats.filter(\.alive).map(\.id) }
    private var discussionSeconds: TimeInterval {
        living.count < 10 ? 90 : seats.count >= 16 ? 180 : 120
    }
    private var ballotSeconds: TimeInterval { seats.count >= 16 ? 30 : seats.count >= 10 ? 25 : 20 }

    private func targets(for id: Int) -> [Int] {
        let others = living.filter { $0 != id }
        if !living.contains(id) {
            return phase == .ballot && roles[id] == .holdout && holdoutBanished && !holdoutSpent ? living : []
        }
        switch phase {
        case .suspicion, .ballot: return others + (timedActions ? [] : [0])
        case .runoff: return others.filter { runoff.contains($0) } + (timedActions ? [] : [0])
        case .speaker: return others + [0]
        case .firstChoice, .finalChoice:
            if roles[id]?.isWerewolf == true { return living.filter { roles[$0]?.isWerewolf == false } + (timedActions ? [] : [0]) }
            if roles[id] == .protector { return living.filter { $0 != shields[id] } + (timedActions ? [] : [0]) }
            return others + (timedActions ? [] : [0])
        default: return []
        }
    }

    private mutating func transition(_ phase: Phase, now: Date, seconds: TimeInterval? = nil) {
        self.phase = phase
        revision += 1
        deadline = timedActions ? seconds.map { now.addingTimeInterval($0) } : nil
        pausedRemaining = nil
    }

    private mutating func resetRound() {
        actions.removeAll()
        suspicion = []
        votes = []
        runoff = []
        speaker = nil
        victim = nil
        banished = nil
        allegiance = nil
        pendingDecoy = false
    }

    private func tally(_ picks: [Int]) -> [Tally] {
        Dictionary(grouping: picks.filter { $0 != 0 }, by: { $0 })
            .map { Tally(id: $0.key, count: $0.value.count) }
            .sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }

    private func leaders(_ totals: [Tally]) -> [Int] {
        totals.prefix { $0.count == totals.first?.count }.map(\.id)
    }

    private func finalChoice(_ id: Int) -> Int? { actions[.finalChoice]?[id] ?? actions[.firstChoice]?[id] }

    private mutating func announce(now: Date, attack: Bool) {
        suspicion = tally(Array((actions[.suspicion] ?? [:]).values))
        if attack {
            let pack = living.filter { roles[$0]?.isWerewolf == true }
            let leaders = leaders(tally(pack.compactMap { finalChoice($0) }))
            let protectors = living.filter { roles[$0] == .protector }
            shields = Dictionary(uniqueKeysWithValues: protectors.compactMap { id in finalChoice(id).flatMap { $0 == 0 ? nil : (id, $0) } })
            if !leaders.isEmpty {
                let target = leaders[chooseIndex(leaders.count)]
                if !shields.values.contains(target) {
                    victim = target
                    eliminate(target)
                }
            }
        }
        if winner != nil { transition(.result, now: now); return }
        let suggestions = actions[.speaker] ?? [:]
        if !decoySpent, let decoy = living.first(where: { roles[$0] == .decoy }),
           let choice = suggestions[decoy], living.contains(choice) {
            speaker = choice
            pendingDecoy = true
        } else {
            speaker = (tally(Array(suggestions.values)).map(\.id) + suspicion.map(\.id) + living)
                .first { living.contains($0) }
        }
        transition(.announcement, now: now)
    }

    private mutating func resolveBallot(now: Date) {
        votes = tally(Array((actions[phase] ?? [:]).values))
        let top = leaders(votes)
        if phase == .ballot && top.count > 1 {
            runoff = top
            transition(.runoff, now: now, seconds: ballotSeconds)
            return
        }
        if top.count == 1, let target = top.first {
            banished = target
            if roles[target] == .holdout { holdoutBanished = true }
            allegiance = roles[target]?.isWerewolf == true ? .werewolves : .loyalists
            eliminate(target)
        }
        transition(.result, now: now)
    }

    private mutating func eliminate(_ id: Int) {
        if let index = seats.firstIndex(where: { $0.id == id }) { seats[index].alive = false }
        let wolves = living.filter { roles[$0]?.isWerewolf == true }.count
        winner = wolves == 0 ? .loyalists : wolves * 2 >= living.count ? .werewolves : nil
    }
}

public struct VillageCharacter: Codable, Equatable {
    public let id: Int
    public let name: String
    public let introduction: String

    static let deck: [Self] = [
        Self(id: 0, name: "Miller", introduction: "I carry a brass key and take the creek path home."),
        Self(id: 1, name: "Courier", introduction: "I deliver letters along the creek path."),
        Self(id: 2, name: "Baker", introduction: "I bring bread to the mill before sunrise."),
        Self(id: 3, name: "Ferryman", introduction: "I tie up my boat by the old stone steps."),
        Self(id: 4, name: "Blacksmith", introduction: "I keep a spare brass key for my forge."),
        Self(id: 5, name: "Tailor", introduction: "I mend bright scarves for the lantern parade."),
        Self(id: 6, name: "Beekeeper", introduction: "I check my hives beside the garden wall."),
        Self(id: 7, name: "Gardener", introduction: "I water the flowers along the mill path."),
        Self(id: 8, name: "Clockmaker", introduction: "I wind the tower clock just before dusk."),
        Self(id: 9, name: "Potter", introduction: "I leave clay jugs near the stone steps."),
        Self(id: 10, name: "Village Cook", introduction: "I bring berry buns to the village square."),
        Self(id: 11, name: "Lamplighter", introduction: "I light the amber lanterns along the creek."),
        Self(id: 12, name: "Carpenter", introduction: "I keep a coil of rope by the footbridge."),
        Self(id: 13, name: "Herbalist", introduction: "I pick lavender near the old mill wall."),
        Self(id: 14, name: "Bookseller", introduction: "I wrap books in purple cloth."),
        Self(id: 15, name: "Cheesemaker", introduction: "I carry a flour-dusted basket to market."),
        Self(id: 16, name: "Bell Ringer", introduction: "I check the bell rope after sunset."),
        Self(id: 17, name: "Glassmaker", introduction: "I deliver amber lantern glass to the square."),
        Self(id: 18, name: "Mapmaker", introduction: "I sketch the footbridge from the creek bank."),
        Self(id: 19, name: "Toymaker", introduction: "I leave wooden toys at the village square."),
    ]
}

public struct OpeningClue: Codable, Equatable {
    public let title: String
    public let observation: String
    public let image: Int

    // All observations come from the same event by the mill and creek after dusk.
    static let deck: [Self] = [
        Self(title: "A brass key", observation: "You found a brass key by the mill gate.", image: 6),
        Self(title: "Flour tracks", observation: "You saw floury footprints heading from the mill toward the creek.", image: 7),
        Self(title: "An amber lantern", observation: "You saw an amber lantern flare beside the mill wheel.", image: 8),
        Self(title: "Open gate", observation: "You noticed the mill gate was ajar before anyone came down the path.", image: 6),
        Self(title: "Two sets of tracks", observation: "You saw a second set of floury tracks cross the first near the creek.", image: 7),
        Self(title: "A light downstream", observation: "You watched an amber glow drift downstream in the water’s reflection.", image: 8),
        Self(title: "A key in the dust", observation: "You saw a clean patch in the gate dust where the brass key had landed.", image: 6),
        Self(title: "Tracks at the bend", observation: "You noticed the flour tracks turn away from the stone steps.", image: 7),
        Self(title: "A lantern on the ledge", observation: "You saw someone set a lit lantern on the mill’s stone ledge.", image: 8),
        Self(title: "A low latch", observation: "You heard the low latch on the mill gate rattle just after dusk.", image: 6),
        Self(title: "Flour on the bank", observation: "You saw a white dusting on the creek bank below the path.", image: 7),
        Self(title: "A brief shadow", observation: "You saw a shadow cross the lantern light by the wheel.", image: 8),
        Self(title: "Scratches at the gate", observation: "You noticed fresh scratches below the lock as you passed the mill gate.", image: 6),
        Self(title: "A trail cut short", observation: "You saw the flour marks disappear where the path met wet stones.", image: 7),
        Self(title: "Light in the window", observation: "You saw amber light reflected in the mill’s upper window.", image: 8),
        Self(title: "A closed gate", observation: "On your way back, you saw the mill gate had swung shut.", image: 6),
    ]
}
