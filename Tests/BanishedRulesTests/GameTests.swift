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
        return (game, seats)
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
}
