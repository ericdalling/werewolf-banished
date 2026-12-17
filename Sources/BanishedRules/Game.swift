import Foundation

public enum Role: String, Codable {
    case werewolf, decoy, loyalist, protector, holdout, minion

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

public enum EliminationNotice: String, Codable {
    case nightAttack, banishment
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
    public let knownWerewolves: [Int]
    public let firstPicks: [Int: Int]
    public let ready: Bool
    public let clue: OpeningClue?
    public let pendingPick: Int?
    public let pickVersion: Int
    public let packCounts: [Tally]
    public let canLookCloser: Bool
    public let bonusQueued: Bool
    public let dawnClues: [DawnClue]
    public let canPassInvitation: Bool
    public let elimination: EliminationNotice?
}

public struct Game {
    public private(set) var phase = Phase.lobby
    private var minionMode = false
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
    private var pendingPicks: [Int: Int] = [:]
    private var pickVersions: [Int: Int] = [:]
    private var bonusUsed: Set<Int> = []
    private var bonusQueued: Set<Int> = []
    private var dawnClues: [Int: [DawnClue]] = [:]
    private var outcomes: [Int: EliminationNotice] = [:]
    private var events = DawnClue.events
    private var openingSceneIndex = 0

    private var isStorybookNight: Bool { !timedActions && phase == .firstChoice }
    public var canPause: Bool {
        deadline != nil || (!timedActions && [.firstChoice, .announcement, .discussion, .ballot, .runoff].contains(phase))
    }

    public func hasMissingAction(for id: Int) -> Bool {
        !timedActions && living.contains(id) && actions[phase]?[id] == nil && targets(for: id).contains(0)
    }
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

    public static func roles(for count: Int, minionMode: Bool = false) throws -> [Role] {
        if minionMode {
            guard count == 5 else { throw GameError.invalidCount }
            return [.werewolf, .protector, .loyalist, .loyalist, .minion]
        }
        if count == 4 { return [.werewolf, .loyalist, .loyalist, .loyalist] }
        guard (5...20).contains(count) else { throw GameError.invalidCount }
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

    public mutating func start(now: Date, minionMode: Bool? = nil) throws {
        guard phase == .lobby || phase == .finished else { throw GameError.unavailable }
        let useMinion = minionMode ?? (phase == .finished && self.minionMode)
        let deck = try Self.roles(for: seats.count, minionMode: useMinion).shuffled()
        self.minionMode = useMinion
        roles = Dictionary(uniqueKeysWithValues: zip(seats.map(\.id), deck))
        let characters = VillageCharacter.deck.shuffled()
        for index in seats.indices {
            seats[index].alive = true
            seats[index].character = characters[index]
        }
        let openingScenes = DawnClue.openingEvents
        openingClues = dealObservations(for: openingScenes[openingSceneIndex % openingScenes.count])
        openingSceneIndex += 1
        introductionIndex = nil
        ready.removeAll()
        shields.removeAll()
        holdoutSpent = false
        holdoutBanished = false
        decoySpent = false
        bonusUsed.removeAll()
        outcomes.removeAll()
        events.shuffle()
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
        bonusUsed.removeAll()
        outcomes.removeAll()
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

    public mutating func selectNight(_ token: UUID, revision: Int, target: Int) throws {
        guard revision == self.revision else { throw GameError.stale }
        guard isStorybookNight, pausedRemaining == nil, let id = credentials[token] else { throw GameError.unavailable }
        guard actions[phase]?[id] == nil else { throw GameError.alreadySubmitted }
        guard targets(for: id).contains(target) else { throw GameError.invalidTarget }
        if pendingPicks[id] != target {
            pendingPicks[id] = target
            pickVersions[id, default: 0] += 1
        }
    }

    public mutating func lookCloser(_ token: UUID, revision: Int) throws {
        guard revision == self.revision else { throw GameError.stale }
        guard let id = credentials[token], canQueueBonus(for: id) else { throw GameError.unavailable }
        bonusUsed.insert(id)
        bonusQueued.insert(id)
        pickVersions[id, default: 0] += 1
    }

    private func canQueueBonus(for id: Int) -> Bool {
        isStorybookNight && pausedRemaining == nil && living.contains(id)
            && actions[phase]?[id] == nil && !bonusUsed.contains(id)
    }

    public mutating func passInvitation(_ token: UUID, revision: Int, now: Date) throws {
        guard revision == self.revision else { throw GameError.stale }
        guard !timedActions, phase == .announcement, let id = credentials[token], speaker == id else {
            throw GameError.unavailable
        }
        try narrationFinished(revision: revision, now: now)
    }

    public mutating func submit(_ token: UUID, revision: Int, target: Int, now: Date) throws {
        guard self.revision == revision else { throw GameError.stale }
        guard pausedRemaining == nil, (!timedActions || deadline.map { now < $0 } == true),
              let id = credentials[token] else { throw GameError.unavailable }
        if let previous = actions[phase]?[id] {
            guard previous == target else { throw GameError.alreadySubmitted }
            return
        }
        guard targets(for: id).contains(target), !isStorybookNight || pendingPicks[id] == target else {
            throw GameError.invalidTarget
        }
        actions[phase, default: [:]][id] = target
        if phase == .ballot, !living.contains(id) { holdoutSpent = true }
    }

    public mutating func pause(now: Date) throws {
        guard canPause, pausedRemaining == nil else { throw GameError.unavailable }
        pausedRemaining = max(0, deadline?.timeIntervalSince(now) ?? 0)
        self.deadline = nil
    }

    public mutating func resume(now: Date) throws {
        guard let pausedRemaining else { throw GameError.unavailable }
        deadline = timedActions ? now.addingTimeInterval(pausedRemaining) : nil
        self.pausedRemaining = nil
    }

    // Call after the moderator has finished the matching spoken cue.
    public mutating func narrationFinished(revision: Int, now: Date) throws {
        guard revision == self.revision else { throw GameError.stale }
        guard pausedRemaining == nil else { throw GameError.unavailable }
        switch phase {
        case .announcement:
            if !timedActions { speaker = nil }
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
        guard hasMissingAction(for: id) else { throw GameError.unavailable }
        if isStorybookNight {
            pendingPicks.removeValue(forKey: id)
            pickVersions[id, default: 0] += 1
        }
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
        case .firstChoice:
            if timedActions { transition(.finalChoice, now: now, seconds: 12) }
            else { resolveNight(now: now) }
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
        let showDawn = !timedActions && [.announcement, .discussion, .ballot, .runoff].contains(phase)
        let hideRole = (phase == .reveal && ready.contains(id)) || phase == .introductions || phase == .openingRoundtable
        return PlayerView(room: publicView, id: id, role: hideRole ? nil : roles[id],
                          canAct: pausedRemaining == nil && (phase == .reveal ? !ready.contains(id) : choice == nil && !options.isEmpty),
                          targets: options, submitted: phase == .reveal ? ready.contains(id) : choice != nil,
                          choice: choice, pack: hideRole ? [] : pack.filter { $0 != id },
                          knownWerewolves: !hideRole && living.contains(id) && roles[id] == .minion
                              ? living.filter { roles[$0]?.isWerewolf == true } : [],
                          firstPicks: phase == .finalChoice ? (actions[.firstChoice] ?? [:]).filter { pack.contains($0.key) } : [:],
                          ready: ready.contains(id), clue: phase == .openingRoundtable ? openingClues[id] : nil,
                          pendingPick: isStorybookNight ? pendingPicks[id] : nil, pickVersion: pickVersions[id] ?? 0,
                          packCounts: isStorybookNight ? tally(pack.compactMap { pendingPicks[$0] }) : [],
                          canLookCloser: canQueueBonus(for: id), bonusQueued: isStorybookNight && bonusQueued.contains(id),
                          dawnClues: showDawn ? dawnClues[id, default: []] : [],
                          canPassInvitation: !timedActions && phase == .announcement && speaker == id,
                          elimination: outcomes[id])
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
        pendingPicks.removeAll()
        pickVersions.removeAll()
        bonusQueued.removeAll()
        dawnClues.removeAll()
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
            let picks = Dictionary(uniqueKeysWithValues: living.compactMap { id in finalChoice(id).map { (id, $0) } })
            resolveAttack(picks)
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

    private mutating func resolveNight(now: Date) {
        let locked = actions[.firstChoice] ?? [:]
        resolveAttack(locked)
        if winner != nil { transition(.result, now: now); return }

        let observers = living.filter { roles[$0]?.isWerewolf == false }
        let event = events[(round - 1) % events.count]
        dawnClues = dealObservations(for: event).mapValues { [$0] }
        for id in bonusQueued { dawnClues[id]?.append(event.detail) }
        let nominations = observers.filter { roles[$0] != .protector }
            .compactMap { locked[$0] }.filter { living.contains($0) }
        let nominees = leaders(tally(nominations))
        speaker = nominees.count == 1 ? nominees.first : nil
        transition(speaker == nil ? .discussion : .announcement, now: now)
    }

    // A wolf was present at the scene. The anonymous observations narrow the
    // witnesses to a group, never to one character or the night's target.
    private func dealObservations(for event: DawnClue.Event) -> [Int: DawnClue] {
        let villagers = seats.filter(\.alive)
        let wolves = villagers.filter { roles[$0.id]?.isWerewolf == true }
            .compactMap(\.character).sorted { $0.id < $1.id }
        guard !wolves.isEmpty else { return [:] }
        let witness = wolves[chooseIndex(wolves.count)]
        let others = observationShuffle(villagers.compactMap(\.character)
            .filter { $0.id != witness.id }.sorted { $0.id < $1.id })
        guard let innocentOrOtherWitness = others.first else { return [:] }
        let shared = [witness, innocentOrOtherWitness]
        let rotating = Array(others.dropFirst())
        let left = shared + rotating.enumerated().filter { $0.offset % 2 == 0 }.prefix(2).map(\.element)
        let right = shared + rotating.enumerated().filter { $0.offset % 2 == 1 }.prefix(2).map(\.element)
        let cards = [event.observation(left, angle: 0), event.observation(right, angle: 1)]
        let readers = observationShuffle(villagers.sorted { ($0.character?.id ?? 0) < ($1.character?.id ?? 0) })
        return Dictionary(uniqueKeysWithValues: readers.enumerated().map { ($0.element.id, cards[$0.offset % cards.count]) })
    }

    private func observationShuffle<T>(_ values: [T]) -> [T] {
        var result = values
        for index in result.indices.reversed() where index > 0 {
            result.swapAt(index, chooseIndex(index + 1))
        }
        return result
    }

    private mutating func resolveAttack(_ picks: [Int: Int]) {
        let pack = living.filter { roles[$0]?.isWerewolf == true }
        let candidates = leaders(tally(pack.compactMap { picks[$0] }.filter {
            living.contains($0) && roles[$0]?.isWerewolf == false
        }))
        let protectors = living.filter { roles[$0] == .protector }
        shields = Dictionary(uniqueKeysWithValues: protectors.compactMap { id in
            guard let target = picks[id], living.contains(target), shields[id] != target else { return nil }
            return (id, target)
        })
        if !candidates.isEmpty {
            let target = candidates[chooseIndex(candidates.count)]
            if !shields.values.contains(target) {
                victim = target
                outcomes[target] = .nightAttack
                eliminate(target)
            }
        }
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
            outcomes[target] = .banishment
            if roles[target] == .holdout { holdoutBanished = true }
            // The public reveal keeps the Minion's villager cover until the full end-game reveal.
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

public typealias OpeningClue = DawnClue

public struct DawnClue: Codable, Equatable {
    public let event: String
    public let observation: String
    public let illustrations: [Illustration]
    public let candidates: [Int]

    public struct Illustration: Codable, Equatable {
        public let atlas: String
        public let tile: Int
        public let description: String
    }

    fileprivate struct Event {
        let name: String
        let scene: String
        let art: Illustration
        let detailText: String

        init(_ name: String, _ scene: String, tile: Int, alt: String, detail: String) {
            self.name = name
            self.scene = scene
            self.art = Illustration(atlas: "village-scenes", tile: tile, description: alt)
            self.detailText = detail
        }

        var detail: DawnClue {
            DawnClue(event: name, observation: detailText, illustrations: [art], candidates: [])
        }

        func observation(_ group: [VillageCharacter], angle: Int) -> DawnClue {
            // Alphabetizing public names avoids making the hidden witness's position a tell.
            let sorted = group.sorted { $0.name < $1.name }
            let names = sorted.map(\.name)
            let list = names.dropLast().joined(separator: ", ") + (names.count > 2 ? ", and " : " and ") + (names.last ?? "")
            let perspective = angle == 0
                ? "From the lane, you could see that only the \(list) were close enough to see it."
                : "From the far side, you could see that only the \(list) had an unobstructed view."
            return DawnClue(event: name, observation: "\(scene) \(perspective)",
                            illustrations: [art], candidates: sorted.map(\.id))
        }
    }

    fileprivate static let openingEvents: [Event] = [
        Event("A signal at the old mill", "Someone flashed a lantern twice by the mill.",
              tile: 3, alt: "An old mill beside the creek", detail: "The mill wheel was still."),
        Event("A knock at the footbridge", "Three sharp knocks echoed off the footbridge.",
              tile: 2, alt: "A stone footbridge", detail: "The water below the bridge was still.")
    ]

    fileprivate static let events: [Event] = [
        Event("A signal at the footbridge", "Someone flashed a lamp twice by the footbridge.",
              tile: 2, alt: "A stone footbridge lit at night", detail: "Amber light also reflected off the water. You couldn't tell where that reflection came from."),
        Event("After the lantern parade", "A bell rang once after the parade emptied the square.",
              tile: 5, alt: "Bright lanterns over the village street", detail: "A string of parade lanterns was still lit, though it did not show who rang the bell."),
        Event("The early market", "Someone struck the closed market gate before dawn.",
              tile: 4, alt: "An empty village pavilion", detail: "Fresh flour was scattered by a stall, which was a normal sight on market days."),
        Event("A light at the old mill", "A lantern flashed twice beside the old mill wheel.",
              tile: 3, alt: "A mill wheel by the creek", detail: "The mill gate was ajar. Wind often moved it even when nobody was there.")
    ]
}
