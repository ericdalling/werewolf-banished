import Foundation
import XCTest
@testable import BanishedRules

final class GameTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 100)

    private func start(_ count: Int) throws -> (Game, [UUID]) {
        var game = Game(chooseIndex: { $0 - 1 })
        var seats: [UUID] = []
        for index in 1...count { seats.append(try game.join("Player \(index)")) }
        try game.start(now: now)
        let revision = game.revision
        for seat in seats { try game.acknowledge(seat, revision: revision, now: now) }
        try finishOpening(&game)
        return (game, seats)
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
        XCTAssertEqual(clues.count, 15)
        XCTAssertEqual(Set(clues.map(\.observation)).count, clues.count)
        for (before, after) in zip(initial, views) {
            XCTAssertEqual(after.clue != nil, before.role?.isWerewolf == false)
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

    private func expire(_ game: inout Game) throws {
        game.tick(now: try XCTUnwrap(game.deadline))
    }

    private func submit(_ game: inout Game, _ seat: UUID, _ target: Int) throws {
        try game.submit(seat, revision: game.revision, target: target, now: try XCTUnwrap(game.deadline).addingTimeInterval(-1))
    }

    private func finishNarration(_ game: inout Game) throws {
        try game.narrationFinished(revision: game.revision, now: now)
    }

    func testUntimedActionsWaitForEveryLivingSeat() throws {
        var game = Game(timedActions: false)
        let seats = try (1...6).map { try game.join("Player \($0)") }
        try game.start(now: now)
        let reveal = game.revision
        for seat in seats { try game.acknowledge(seat, revision: reveal, now: now) }
        try finishOpening(&game)
        XCTAssertEqual(game.phase, .firstChoice)
        XCTAssertNil(game.deadline)
        let revision = game.revision
        for seat in seats.dropLast() {
            try game.submit(seat, revision: revision, target: 0, now: now)
        }
        game.tick(now: now.addingTimeInterval(3600))
        XCTAssertEqual(game.revision, revision)
        try game.submit(seats.last!, revision: revision, target: 0, now: now)
        game.tick(now: now.addingTimeInterval(3601))
        XCTAssertEqual(game.phase, .finalChoice)
        XCTAssertNil(game.deadline)
        XCTAssertThrowsError(try game.submit(seats[0], revision: revision, target: 0, now: now))
    }

    func testCredentialReplacementPreservesLockedChoiceAndRevokesOldToken() throws {
        var game = Game(timedActions: false)
        let seats = try (1...4).map { try game.join("Player \($0)") }
        try game.start(now: now)
        for seat in seats { try game.acknowledge(seat, revision: game.revision, now: now) }
        try finishOpening(&game)
        let original = try game.playerView(seats[0])
        let target = try XCTUnwrap(original.targets.first)
        try game.submit(seats[0], revision: game.revision, target: target, now: now)
        let replacement = try game.replaceCredential(for: original.id)
        XCTAssertThrowsError(try game.playerView(seats[0]))
        let recovered = try game.playerView(replacement)
        XCTAssertEqual(recovered.id, original.id)
        XCTAssertEqual(recovered.role, original.role)
        XCTAssertEqual(recovered.choice, target)
        XCTAssertTrue(recovered.submitted)
        XCTAssertFalse(recovered.canAct)
        XCTAssertEqual(game.publicView.seats.count, 4)
    }

    func testHostExcusesOnlyUnsubmittedEligibleActions() throws {
        var game = Game(timedActions: false)
        let seats = try (1...4).map { try game.join("Player \($0)") }
        try game.start(now: now)
        for seat in seats { try game.acknowledge(seat, revision: game.revision, now: now) }
        try finishOpening(&game)
        let id = try game.playerView(seats[0]).id
        try game.excuseMissingAction(for: id)
        XCTAssertTrue(try game.playerView(seats[0]).submitted)
        XCTAssertThrowsError(try game.excuseMissingAction(for: id))
        for seat in seats.dropFirst() { try game.submit(seat, revision: game.revision, target: 0, now: now) }
        game.tick(now: now)
        XCTAssertEqual(game.phase, .finalChoice)
    }

    func testUntimedAttackPrivacyAndRunoff() throws {
        var game = Game(chooseIndex: { _ in 0 }, timedActions: false)
        let tokens = try (1...6).map { try game.join("Player \($0)") }
        try game.start(now: now)
        for token in tokens { try game.acknowledge(token, revision: game.revision, now: now) }
        try finishOpening(&game)
        let wolf = try XCTUnwrap(tokens.first { try game.playerView($0).role == .werewolf })
        let victim = try XCTUnwrap(tokens.first { try game.playerView($0).role == .loyalist })
        let victimID = try game.playerView(victim).id
        let wolfID = try game.playerView(wolf).id
        for expected in [Phase.firstChoice, .finalChoice, .suspicion, .speaker] {
            XCTAssertEqual(game.phase, expected)
            XCTAssertNil(game.publicView.roles)
            XCTAssertNil(game.publicView.victim)
            for token in tokens {
                let view = try game.playerView(token)
                if token != wolf { XCTAssertTrue(view.firstPicks.isEmpty); XCTAssertTrue(view.pack.isEmpty) }
                let target = token == wolf && [.firstChoice, .finalChoice].contains(expected) ? victimID : 0
                try game.submit(token, revision: game.revision, target: target, now: now)
            }
            game.tick(now: now)
        }
        XCTAssertEqual(game.phase, .announcement)
        XCTAssertEqual(game.publicView.victim, victimID)
        XCTAssertFalse(try game.playerView(victim).canAct)
        try game.narrationFinished(revision: game.revision, now: now)
        try game.endDiscussion(now: now)
        let other = try XCTUnwrap(tokens.first { $0 != wolf && $0 != victim })
        let otherID = try game.playerView(other).id
        for token in tokens where token != victim {
            let target = token == wolf ? otherID : token == other ? wolfID : 0
            try game.submit(token, revision: game.revision, target: target, now: now)
        }
        game.tick(now: now)
        XCTAssertEqual(game.phase, .runoff)
        for token in tokens where token != victim {
            try game.submit(token, revision: game.revision, target: token == wolf ? 0 : wolfID, now: now)
        }
        game.tick(now: now)
        XCTAssertEqual(game.publicView.banished, wolfID)
        XCTAssertEqual(game.publicView.winner, .loyalists)
    }

    func testRoleCounts() throws {
        for count in [0, 3, 5, 21] { XCTAssertThrowsError(try Game.roles(for: count)) }
        for count in [4] + Array(6...20) {
            let roles = try Game.roles(for: count)
            XCTAssertEqual(roles.count, count)
            XCTAssertEqual(roles.filter(\.isWerewolf).count, count / 4)
            XCTAssertEqual(roles.filter { $0 == .protector }.count, count == 4 ? 0 : count >= 16 ? 2 : 1)
            XCTAssertEqual(roles.filter { $0 == .holdout }.count, count >= 12 ? 1 : 0)
            XCTAssertEqual(roles.filter { $0 == .decoy }.count, count >= 16 ? 1 : 0)
        }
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
