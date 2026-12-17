import Foundation
import XCTest
@testable import BanishedRules

final class GameTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 100)

    private func start(_ count: Int, timed: Bool = true) throws -> (Game, [UUID]) {
        var game = Game(chooseIndex: { $0 - 1 }, timedActions: timed)
        var seats: [UUID] = []
        for index in 1...count { seats.append(try game.join("Player \(index)")) }
        try game.start(now: now)
        let revision = game.revision
        for seat in seats { try game.acknowledge(seat, revision: revision, now: now) }
        try finishOpening(&game)
        return (game, seats)
    }

    func testOptionalFivePlayerMinionCoverAndReconnect() throws {
        XCTAssertFalse(try Game.roles(for: 5).contains(.minion))
        XCTAssertThrowsError(try Game.roles(for: 4, minionMode: true))
        XCTAssertThrowsError(try Game.roles(for: 6, minionMode: true))
        var game = Game(timedActions: false)
        let tokens = try (1...5).map { try game.join("Player \($0)") }
        try game.start(now: now, minionMode: true)
        let views = try tokens.map(game.playerView)
        let wolf = try XCTUnwrap(views.first { $0.role == .werewolf })
        let minion = try XCTUnwrap(views.first { $0.role == .minion })
        XCTAssertEqual(minion.knownWerewolves, [wolf.id])
        XCTAssertTrue(minion.pack.isEmpty)
        XCTAssertTrue(views.filter { $0.id != minion.id }.allSatisfy { $0.knownWerewolves.isEmpty })
        XCTAssertTrue(wolf.pack.isEmpty)
        XCTAssertNil(game.publicView.roles)
        let replacement = try game.replaceCredential(for: minion.id)
        XCTAssertThrowsError(try game.playerView(tokens[minion.id - 1]))
        XCTAssertEqual(try game.playerView(replacement).knownWerewolves, [wolf.id])
        let current = tokens.enumerated().map { $0.offset == minion.id - 1 ? replacement : $0.element }
        for token in current { try game.acknowledge(token, revision: game.revision, now: now) }
        while game.phase == .introductions {
            try game.continueOpening(revision: game.revision, now: now)
        }
        XCTAssertEqual(game.phase, .openingRoundtable)
        XCTAssertNotNil(try game.playerView(replacement).clue)
        XCTAssertTrue(try game.playerView(replacement).knownWerewolves.isEmpty)
        try game.continueOpening(revision: game.revision, now: now)
        let night = try game.playerView(replacement)
        XCTAssertTrue(night.packCounts.isEmpty)
        XCTAssertTrue(night.pack.isEmpty)
        XCTAssertTrue(night.targets.contains(wolf.id))
    }

    func testWolfWinDoesNotCountMinionAsWolfAndDoesNotRequireMinionToSurvive() throws {
        for banishMinion in [false, true] {
            var game = Game(timedActions: false)
            let tokens = try (1...5).map { try game.join("Player \($0)") }
            try game.start(now: now, minionMode: true)
            let wolf = try XCTUnwrap(tokens.first { try game.playerView($0).role == .werewolf })
            let minion = try XCTUnwrap(tokens.first { try game.playerView($0).role == .minion })
            let protector = try XCTUnwrap(tokens.first { try game.playerView($0).role == .protector })
            let villagers = tokens.filter { ![wolf, minion, protector].contains($0) }
            for token in tokens { try game.acknowledge(token, revision: game.revision, now: now) }
            try finishOpening(&game)
            let victim = try game.playerView(villagers[0]).id
            for token in tokens { try lockNight(&game, token, token == wolf ? victim : 0) }
            game.tick(now: now)
            XCTAssertEqual(game.phase, .discussion)
            XCTAssertNil(game.publicView.winner)
            try game.endDiscussion(now: now)
            let banished = banishMinion ? minion : villagers[1]
            let target = try game.playerView(banished).id
            for token in tokens where token != villagers[0] {
                try game.submit(token, revision: game.revision, target: token == banished ? 0 : target, now: now)
            }
            game.tick(now: now)
            XCTAssertEqual(game.publicView.banished, target)
            XCTAssertEqual(game.publicView.seats.filter(\.alive).count, 3)
            XCTAssertNil(game.publicView.winner, "A surviving Minion does not give the pack early parity")
            try finishNarration(&game)
            let protectorID = try game.playerView(protector).id
            for token in tokens where token != villagers[0] && token != banished {
                try lockNight(&game, token, token == wolf ? protectorID : 0)
            }
            game.tick(now: now)
            XCTAssertEqual(game.publicView.winner, .werewolves)
            let minionID = try game.playerView(minion).id
            XCTAssertEqual(game.publicView.seats.first { $0.id == minionID }?.alive, !banishMinion)
        }
    }

    private func finishOpening(_ game: inout Game) throws {
        while game.phase == .introductions || game.phase == .openingRoundtable {
            try game.continueOpening(revision: game.revision, now: now)
        }
    }

    func testOpeningDealsPublicCharactersAndPrivateCluesAndRejectsStaleAdvancement() throws {
        var game = Game()
        let tokens = try (1...20).map { try game.join("Player \($0)") }
        try game.start(now: now)
        let revision = game.revision
        let initial = try tokens.map(game.playerView)
        XCTAssertEqual(Set(initial[0].room.seats.compactMap { $0.character?.id }).count, 20)
        XCTAssertNil(game.publicView.roles)
        XCTAssertTrue(initial.allSatisfy { $0.clue == nil })
        let decoy = try XCTUnwrap(initial.first { $0.role == .decoy })
        for view in initial {
            if view.role == .werewolf { XCTAssertTrue(view.pack.contains(decoy.id)) }
            if view.role?.isWerewolf == false { XCTAssertTrue(view.pack.isEmpty) }
        }

        for token in tokens {
            try game.acknowledge(token, revision: revision, now: now)
            try game.acknowledge(token, revision: revision, now: now)
            let view = try game.playerView(token)
            XCTAssertTrue(view.ready)
            XCTAssertNil(view.role)
            XCTAssertTrue(view.pack.isEmpty)
        }
        XCTAssertEqual(game.publicView.readyCount, 20)
        for index in 0..<20 {
            XCTAssertEqual(game.phase, .introductions)
            XCTAssertEqual(game.publicView.introductionIndex, index)
            let revision = game.revision
            try game.continueOpening(revision: revision, now: now)
            XCTAssertThrowsError(try game.continueOpening(revision: revision, now: now))
        }
        XCTAssertEqual(game.phase, .openingRoundtable)
        XCTAssertNil(game.deadline)
        XCTAssertNil(game.publicView.speaker)
        XCTAssertNil(game.publicView.roles)
        XCTAssertTrue(game.publicView.votes.isEmpty)
        let publicJSON = String(decoding: try JSONEncoder().encode(game.publicView), as: UTF8.self)
        XCTAssertFalse(publicJSON.contains("observation"))
        XCTAssertFalse(publicJSON.contains("pack"))
        XCTAssertFalse(publicJSON.contains("roles"))
        let views = try tokens.map(game.playerView)
        let clues = views.compactMap(\.clue)
        XCTAssertEqual(clues.count, 20)
        XCTAssertEqual(Set(clues.map(\.observation)).count, 2)
        XCTAssertEqual(Set(clues.map(\.event)).count, 1)
        XCTAssertNotNil(views.first { $0.id == decoy.id }?.clue)
        for after in views {
            XCTAssertNotNil(after.clue)
            XCTAssertFalse(after.canAct)
            XCTAssertTrue(after.targets.isEmpty)
        }
        let opening = game.revision
        XCTAssertThrowsError(try game.submit(tokens[0], revision: opening, target: 2, now: now))
        XCTAssertThrowsError(try game.endDiscussion(now: now))
        game.tick(now: now.addingTimeInterval(3600))
        XCTAssertEqual(game.revision, opening)
        try game.continueOpening(revision: opening, now: now)
        XCTAssertThrowsError(try game.continueOpening(revision: opening, now: now))
        XCTAssertEqual(game.phase, .firstChoice)
        XCTAssertTrue(try tokens.map(game.playerView).allSatisfy { $0.clue == nil })
    }

    func testOpeningObservationsNarrowDealtSuspectsWithoutNamingARole() throws {
        for count in [4, 5, 6, 20] {
            var game = Game(chooseIndex: { $0 - 1 }, timedActions: false)
            let tokens = try (1...count).map { try game.join("Seat \($0)") }
            try game.start(now: now)
            let privateRoles = try tokens.map(game.playerView)
            for token in tokens { try game.acknowledge(token, revision: game.revision, now: now) }
            for _ in tokens { try game.continueOpening(revision: game.revision, now: now) }
            let views = try tokens.map(game.playerView)
            let cards = try views.map { try XCTUnwrap($0.clue) }
            let groups = Set(cards.map { Set($0.candidates) })
            XCTAssertEqual(groups.count, 2)
            let overlap = groups.reduce(Set(cards[0].candidates)) { $0.intersection($1) }
            XCTAssertEqual(overlap.count, 2)
            let wolfCharacters = Set(privateRoles.filter { $0.role?.isWerewolf == true }.compactMap { wolf in
                wolf.room.seats.first { $0.id == wolf.id }?.character?.id
            })
            XCTAssertFalse(overlap.isDisjoint(with: wolfCharacters))
            let dealtCharacters = Set(game.publicView.seats.compactMap { $0.character?.id })
            for card in cards {
                XCTAssertEqual(card.illustrations.count, 1)
                XCTAssertGreaterThan(card.candidates.count, overlap.count)
                XCTAssertTrue(Set(card.candidates).isSubset(of: dealtCharacters))
                XCTAssertFalse(card.observation.lowercased().contains("werewolf"))
                for id in card.candidates {
                    let name = try XCTUnwrap(VillageCharacter.deck.first { $0.id == id }?.name)
                    XCTAssertTrue(card.observation.contains(name))
                }
            }
            let replacement = try game.replaceCredential(for: views[0].id)
            XCTAssertThrowsError(try game.playerView(tokens[0]))
            XCTAssertEqual(try game.playerView(replacement).clue, cards[0])
        }
    }

    private func expire(_ game: inout Game) throws {
        game.tick(now: try XCTUnwrap(game.deadline))
    }

    private func submit(_ game: inout Game, _ seat: UUID, _ target: Int) throws {
        try game.submit(seat, revision: game.revision, target: target, now: try XCTUnwrap(game.deadline).addingTimeInterval(-1))
    }

    private func finishNarration(_ game: inout Game) throws {
        try game.narrationFinished(revision: game.revision, now: now)
    }

    private func lockNight(_ game: inout Game, _ seat: UUID, _ target: Int) throws {
        try game.selectNight(seat, revision: game.revision, target: target)
        try game.submit(seat, revision: game.revision, target: target, now: now)
    }

    func testUntimedNightWaitsForEveryLivingSeatAndPauses() throws {
        var (game, seats) = try start(6, timed: false)
        let revision = game.revision
        XCTAssertEqual(game.phase, .firstChoice)
        XCTAssertNil(game.deadline)
        XCTAssertThrowsError(try game.submit(seats[0], revision: revision, target: 0, now: now))
        for seat in seats.dropLast() { try lockNight(&game, seat, 0) }
        try game.selectNight(seats.last!, revision: revision, target: 0)
        game.tick(now: now.addingTimeInterval(3600))
        XCTAssertEqual(game.revision, revision)
        try game.pause(now: now)
        XCTAssertTrue(game.publicView.paused)
        XCTAssertThrowsError(try game.submit(seats.last!, revision: revision, target: 0, now: now))
        try game.resume(now: now)
        XCTAssertNil(game.deadline)
        try game.submit(seats.last!, revision: revision, target: 0, now: now)
        game.tick(now: now)
        XCTAssertEqual(game.phase, .discussion)
        XCTAssertNil(game.publicView.victim)
        XCTAssertNil(game.publicView.speaker)
        XCTAssertThrowsError(try game.submit(seats[0], revision: revision, target: 0, now: now))
    }

    func testCredentialReplacementPreservesPendingAndLockedNightSelection() throws {
        var (game, seats) = try start(4, timed: false)
        let original = try game.playerView(seats[0])
        let target = try XCTUnwrap(original.targets.first)
        try game.selectNight(seats[0], revision: game.revision, target: target)
        let replacement = try game.replaceCredential(for: original.id)
        XCTAssertThrowsError(try game.playerView(seats[0]))
        XCTAssertEqual(try game.playerView(replacement).pendingPick, target)
        try game.submit(replacement, revision: game.revision, target: target, now: now)
        try game.submit(replacement, revision: game.revision, target: target, now: now)
        XCTAssertThrowsError(try game.selectNight(replacement, revision: game.revision, target: 0))
        let recovered = try game.playerView(replacement)
        XCTAssertEqual(recovered.role, original.role)
        XCTAssertEqual(recovered.choice, target)
        XCTAssertTrue(recovered.submitted)
        XCTAssertFalse(recovered.canAct)
        XCTAssertEqual(game.publicView.seats.count, 4)
    }

    func testExcusedWolfProvisionalPickDoesNotResolve() throws {
        var (game, seats) = try start(4, timed: false)
        let wolf = try XCTUnwrap(seats.first { try game.playerView($0).role == .werewolf })
        let view = try game.playerView(wolf)
        try game.selectNight(wolf, revision: game.revision, target: try XCTUnwrap(view.targets.first))
        XCTAssertEqual(try game.playerView(wolf).packCounts.first?.count, 1)
        try game.excuseMissingAction(for: view.id)
        XCTAssertTrue(try game.playerView(wolf).submitted)
        XCTAssertTrue(try game.playerView(wolf).packCounts.isEmpty)
        XCTAssertThrowsError(try game.excuseMissingAction(for: view.id))
        for seat in seats where seat != wolf { try lockNight(&game, seat, 0) }
        game.tick(now: now)
        XCTAssertNil(game.publicView.victim)
        XCTAssertEqual(game.phase, .discussion)
    }

    func testStorybookPackRevisesLivePicksAndOnlyLockedTieResolves() throws {
        var (game, seats) = try start(8, timed: false)
        let wolves = try seats.filter { try game.playerView($0).role == .werewolf }
        let loyalists = seats.filter { !wolves.contains($0) }
        let targets = try game.playerView(wolves[0]).targets
        try game.selectNight(wolves[0], revision: game.revision, target: targets[0])
        XCTAssertEqual(try game.playerView(wolves[1]).packCounts, [Tally(id: targets[0], count: 1)])
        try game.selectNight(wolves[0], revision: game.revision, target: targets[1])
        XCTAssertEqual(try game.playerView(wolves[1]).packCounts, [Tally(id: targets[1], count: 1)])
        try lockNight(&game, wolves[1], targets[0])
        XCTAssertEqual(try game.playerView(wolves[0]).packCounts.count, 2)
        for loyalist in loyalists {
            XCTAssertTrue(try game.playerView(loyalist).packCounts.isEmpty)
            try lockNight(&game, loyalist, 0)
        }
        game.tick(now: now)
        XCTAssertEqual(game.phase, .firstChoice)
        try game.submit(wolves[0], revision: game.revision, target: targets[1], now: now)
        game.tick(now: now)
        XCTAssertEqual(game.publicView.victim, targets[1])
        let victim = try XCTUnwrap(loyalists.first { try game.playerView($0).id == targets[1] })
        XCTAssertEqual(try game.playerView(victim).elimination, .nightAttack)
        XCTAssertTrue(try game.playerView(victim).dawnClues.isEmpty)
        XCTAssertEqual(try game.playerView(wolves[0]).dawnClues.count, 1)
        let json = String(decoding: try JSONEncoder().encode(game.publicView), as: UTF8.self)
        for privateField in ["pendingPick", "packCounts", "dawnClues", "bonus", "nominations", "observation"] {
            XCTAssertFalse(json.contains(privateField))
        }
    }

    func testStorybookAttackUsesLockedPlurality() throws {
        var (game, seats) = try start(12, timed: false)
        let wolves = try seats.filter { try game.playerView($0).role?.isWerewolf == true }
        let villagers = seats.filter { !wolves.contains($0) }
        let targets = try game.playerView(wolves[0]).targets
        try lockNight(&game, wolves[0], targets[0])
        try lockNight(&game, wolves[1], targets[1])
        try lockNight(&game, wolves[2], targets[0])
        for seat in villagers { try lockNight(&game, seat, 0) }
        game.tick(now: now)
        XCTAssertEqual(game.publicView.victim, targets[0])
    }

    func testShieldDawnCluesPassAndRunoffAcrossTwoRounds() throws {
        var (game, seats) = try start(6, timed: false)
        let wolf = try XCTUnwrap(seats.first { try game.playerView($0).role == .werewolf })
        let protector = try XCTUnwrap(seats.first { try game.playerView($0).role == .protector })
        let ordinary = seats.filter { $0 != wolf && $0 != protector }
        let wolfID = try game.playerView(wolf).id
        let protectedID = try game.playerView(ordinary[0]).id
        try game.lookCloser(ordinary[0], revision: game.revision)
        XCTAssertThrowsError(try game.lookCloser(ordinary[0], revision: game.revision))
        try game.lookCloser(wolf, revision: game.revision)
        XCTAssertFalse(try game.playerView(ordinary[1]).bonusQueued)
        try lockNight(&game, wolf, protectedID)
        try lockNight(&game, protector, protectedID)
        for seat in ordinary { try lockNight(&game, seat, wolfID) }
        game.tick(now: now)
        XCTAssertNil(game.publicView.victim)
        XCTAssertEqual(game.publicView.speaker, wolfID)
        let dawn = game.revision
        XCTAssertThrowsError(try game.passInvitation(protector, revision: dawn, now: now))
        try game.passInvitation(wolf, revision: dawn, now: now)
        XCTAssertThrowsError(try game.passInvitation(wolf, revision: dawn, now: now))
        XCTAssertEqual(game.phase, .discussion)
        XCTAssertNil(game.publicView.speaker)
        let firstClues = try seats.map { try game.playerView($0).dawnClues }
        let event = try XCTUnwrap(firstClues.first?.first?.event)
        XCTAssertEqual(Set(firstClues.compactMap { $0.first?.observation }).count, 2)
        XCTAssertTrue(firstClues.joined().allSatisfy { $0.event == event && !$0.illustrations.isEmpty })
        let bonusClues = try game.playerView(ordinary[0]).dawnClues
        XCTAssertEqual(bonusClues.count, 2)
        XCTAssertFalse(bonusClues[0].observation.contains(bonusClues[1].observation))
        XCTAssertEqual(try game.playerView(wolf).dawnClues.count, 2)

        try game.endDiscussion(now: now)
        for seat in seats {
            let pick = seat == wolf ? protectedID : seat == ordinary[0] ? wolfID : 0
            try game.submit(seat, revision: game.revision, target: pick, now: now)
        }
        game.tick(now: now)
        XCTAssertEqual(game.phase, .runoff)
        for seat in seats { try game.submit(seat, revision: game.revision, target: 0, now: now) }
        game.tick(now: now)
        XCTAssertNil(game.publicView.banished)
        try finishNarration(&game)
        XCTAssertFalse(try game.playerView(protector).targets.contains(protectedID))
        XCTAssertFalse(try game.playerView(ordinary[0]).canLookCloser)
        XCTAssertTrue(try game.playerView(ordinary[1]).canLookCloser)
        let firstNominee = try game.playerView(ordinary[0]).id
        let secondNominee = try game.playerView(ordinary[1]).id
        for seat in seats {
            let pick = seat == ordinary[0] ? secondNominee : seat == ordinary[1] ? firstNominee : 0
            try lockNight(&game, seat, pick)
        }
        game.tick(now: now)
        XCTAssertEqual(game.phase, .discussion)
        XCTAssertNil(game.publicView.speaker)
        XCTAssertNotEqual(try game.playerView(ordinary[0]).dawnClues.first?.event, event)
        XCTAssertEqual(try game.playerView(ordinary[0]).dawnClues.count, 1)
    }

    func testRoleCounts() throws {
        for count in [0, 1, 2, 3, 21] { XCTAssertThrowsError(try Game.roles(for: count)) }
        for count in 4...20 {
            let roles = try Game.roles(for: count)
            XCTAssertEqual(roles.count, count)
            XCTAssertEqual(roles.filter(\.isWerewolf).count, count / 4)
            XCTAssertEqual(roles.filter { $0 == .protector }.count, count == 4 ? 0 : count >= 16 ? 2 : 1)
            XCTAssertEqual(roles.filter { $0 == .holdout }.count, count >= 12 ? 1 : 0)
            XCTAssertEqual(roles.filter { $0 == .decoy }.count, count >= 16 ? 1 : 0)
        }
    }

    func testLobbyStartsAtEverySupportedCount() throws {
        var lobby = Game()
        let seats = try (1...20).map { try lobby.join("Player \($0)") }
        XCTAssertThrowsError(try lobby.join("Player 21"))
        XCTAssertEqual(lobby.publicView.seats.count, 20)
        for count in 0...20 {
            var room = Game()
            let credentials = try (0..<count).map { try room.join("Player \($0 + 1)") }
            if count < 4 {
                XCTAssertThrowsError(try room.start(now: now))
                XCTAssertEqual(room.phase, .lobby)
                continue
            }
            try room.start(now: now)
            XCTAssertEqual(room.phase, .reveal)
            XCTAssertEqual(room.publicView.seats.count, count)
            XCTAssertEqual(Set(room.publicView.seats.compactMap { $0.character?.id }).count, count)
            XCTAssertEqual(try credentials.compactMap { try room.playerView($0).role }.count, count)
        }
        XCTAssertEqual(seats.count, 20)
    }

    func testFivePlayersUseStandardRoleMix() throws {
        XCTAssertEqual(try Game.roles(for: 5), [.werewolf, .protector, .loyalist, .loyalist, .loyalist])
        let (game, seats) = try start(5, timed: false)
        let roles = try seats.compactMap { try game.playerView($0).role }
        XCTAssertEqual(roles.filter { $0 == .werewolf }.count, 1)
        XCTAssertEqual(roles.filter { $0 == .protector }.count, 1)
        XCTAssertEqual(roles.filter { $0 == .loyalist }.count, 3)
    }

    func testQuickPlayAllFourVoteBeforeAnyAttack() throws {
        for catchWolf in [true, false] {
            var (game, seats) = try start(4)
            let wolf = try XCTUnwrap(seats.first { try game.playerView($0).role == .werewolf })
            let loyalists = seats.filter { $0 != wolf }
            let target = try game.playerView(catchWolf ? wolf : loyalists[0]).id
            try expire(&game)
            XCTAssertEqual(game.phase, .announcement)
            XCTAssertNil(game.publicView.victim)
            try finishNarration(&game)
            try expire(&game)
            XCTAssertEqual(game.phase, .ballot)
            XCTAssertEqual(game.publicView.seats.filter(\.alive).count, 4)
            for seat in seats where try game.playerView(seat).id != target {
                try submit(&game, seat, target)
            }
            try expire(&game)
            if catchWolf {
                XCTAssertEqual(game.publicView.winner, .loyalists)
            } else {
                XCTAssertNil(game.publicView.winner)
                try finishNarration(&game)
                try expire(&game)
                let victim = try XCTUnwrap(game.playerView(wolf).targets.first)
                try submit(&game, wolf, victim)
                try expire(&game)
                try expire(&game)
                try expire(&game)
                XCTAssertEqual(game.publicView.winner, .werewolves)
            }
            try finishNarration(&game)
            XCTAssertEqual(game.publicView.roles?.count, 4)
            try game.start(now: now)
            XCTAssertNil(game.publicView.roles)
            XCTAssertEqual(game.publicView.seats.filter(\.alive).count, 4)
        }
    }

    func testPackPicksArePrivateAndTiesChooseAmongLeaders() throws {
        var (game, seats) = try start(8)
        let wolves = try seats.filter { try game.playerView($0).role?.isWerewolf == true }
        let loyalist = try XCTUnwrap(seats.first { !wolves.contains($0) })
        XCTAssertNil(game.publicView.roles)
        try expire(&game)
        let targets = try game.playerView(wolves[0]).targets
        try submit(&game, wolves[0], targets[0])
        try submit(&game, wolves[1], targets[1])
        try expire(&game)
        XCTAssertEqual(try game.playerView(wolves[0]).firstPicks.count, 2)
        XCTAssertTrue(try game.playerView(loyalist).firstPicks.isEmpty)
        try expire(&game)
        try expire(&game)
        XCTAssertEqual(game.publicView.victim, targets[1])
    }

    func testHoldoutCanSpendOnlyOneVoteAndCannotVoteInRunoff() throws {
        var (game, seats) = try start(12)
        let holdout = try XCTUnwrap(seats.first { try game.playerView($0).role == .holdout })
        let voters = seats.filter { $0 != holdout }
        let holdoutID = try game.playerView(holdout).id
        for _ in 0..<4 { try expire(&game) }
        try finishNarration(&game)
        try expire(&game)
        try submit(&game, voters[0], holdoutID)
        try expire(&game)
        XCTAssertEqual(game.publicView.banished, holdoutID)
        XCTAssertEqual(game.publicView.allegiance, .loyalists)
        try finishNarration(&game)
        for _ in 0..<4 { try expire(&game) }
        try finishNarration(&game)
        try expire(&game)
        let first = try game.playerView(voters[0]).id
        let second = try game.playerView(voters[1]).id
        try submit(&game, holdout, first)
        try submit(&game, voters[0], second)
        try expire(&game)
        XCTAssertEqual(game.phase, .runoff)
        XCTAssertFalse(try game.playerView(holdout).canAct)
        try expire(&game)
        XCTAssertNil(game.publicView.banished)
        try finishNarration(&game)
        for _ in 0..<4 { try expire(&game) }
        try finishNarration(&game)
        try expire(&game)
        XCTAssertFalse(try game.playerView(holdout).canAct)
    }

    func testDecoyOverridesSpeakerOnlyOnce() throws {
        var (game, seats) = try start(16)
        let decoy = try XCTUnwrap(seats.first { try game.playerView($0).role == .decoy })
        let wolf = try XCTUnwrap(seats.first { try game.playerView($0).role == .werewolf })
        let decoyID = try game.playerView(decoy).id
        XCTAssertTrue(try game.playerView(wolf).pack.contains(decoyID))
        let other = try XCTUnwrap(seats.last { $0 != decoy })
        let decoyTarget = try game.playerView(other).id
        for attempt in 0..<2 {
            try submit(&game, other, decoyID)
            for _ in 0..<3 { try expire(&game) }
            try submit(&game, decoy, decoyTarget)
            try submit(&game, other, decoyID)
            if attempt == 1 {
                let additional = try XCTUnwrap(seats.first { $0 != decoy && $0 != other })
                try submit(&game, additional, decoyID)
            }
            try expire(&game)
            XCTAssertEqual(game.publicView.speaker, attempt == 0 ? decoyTarget : decoyID)
            XCTAssertEqual(game.publicView.suspicion, [Tally(id: decoyID, count: 1)])
            try finishNarration(&game)
            try expire(&game)
            try expire(&game)
            try finishNarration(&game)
        }
    }

    func testTwentySeatsPauseAndResumeWithoutLeakingSubmissions() throws {
        var (game, seats) = try start(20)
        let first = seats[0]
        let target = try XCTUnwrap(game.playerView(first).targets.first)
        let revision = game.revision
        try submit(&game, first, target)
        try submit(&game, first, target)
        XCTAssertThrowsError(try submit(&game, first, 0))
        let snapshot = game.publicView
        XCTAssertTrue(snapshot.suspicion.isEmpty)
        XCTAssertNil(snapshot.roles)
        XCTAssertTrue(try game.playerView(first).submitted)
        XCTAssertEqual(try game.playerView(first).choice, target)
        for seat in seats.dropFirst() { XCTAssertFalse(try game.playerView(seat).submitted) }
        try game.pause(now: now.addingTimeInterval(2))
        game.tick(now: now.addingTimeInterval(100))
        XCTAssertEqual(game.revision, revision)
        try game.resume(now: now.addingTimeInterval(100))
        XCTAssertEqual(game.deadline, now.addingTimeInterval(106))
        try expire(&game)
        XCTAssertThrowsError(try game.submit(first, revision: revision, target: target, now: now))
    }
}
