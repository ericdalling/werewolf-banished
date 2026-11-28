import { test } from 'node:test'
import assert from 'node:assert/strict'
import { Game, supported } from './game.mjs'

function setup(count) {
  const game = new Game()
  for (let i = 0; i < count; i++) game.join('Player')
  game.start()
  return game
}

function reveal(game) {
  for (const player of game.players) game.submit(player.token, game.revision, 0, null)
  game.advance(game.revision)
}

function expire(game) {
  game.deadline = Date.now() - 1
  game.advance(game.revision, true)
}

test('supported counts and role privacy', () => {
  for (const [count, valid] of [[3,false],[4,true],[5,false],[6,true],[20,true],[21,false]]) {
    assert.equal(supported(count), valid)
    if (!valid) assert.throws(() => setup(count))
  }
  const game = setup(20)
  assert.equal(game.view().player, null)
  assert.ok(game.view().roster.every(seat => !('role' in seat) && !('token' in seat)))
  assert.throws(() => game.view('bad'))
  const loyalist = game.players.find(seat => seat.role === 'Loyalist')
  assert.deepEqual(game.view(loyalist.token).player.pack, [])
})

test('opening tally leads to discussion before the first attack', () => {
  const game = setup(4)
  reveal(game)
  const wolf = game.players.find(seat => seat.role === 'Werewolf')
  const victim = game.players.find(seat => seat !== wolf)
  for (const player of game.players) {
    const revision = game.revision
    const picks = [wolf.id, victim.id, victim.id, null]
    picks.forEach((pick, index) => {
      game.submit(player.token, revision, index, pick)
      game.submit(player.token, revision, index, pick)
    })
  }
  const previous = game.revision
  expire(game)
  assert.equal(game.phase, 'discussion')
  assert.equal(game.living.length, 4)
  assert.deepEqual(game.view().tally, [[wolf.id, 4]])
  assert.throws(() => game.submit(wolf.token, previous, 0, null))
  assert.throws(() => game.submit(wolf.token, game.revision, 0, null))
  game.advance(game.revision)
  assert.equal(game.living.length, 3)
  for (const player of game.living) game.submit(player.token, game.revision, 0, wolf.id)
  game.advance(game.revision)
  assert.equal(game.winner, 'Loyalists')
  game.start()
  assert.equal(game.phase, 'reveal')
  assert.equal(game.winner, null)
  assert.equal(game.living.length, 4)
})

test('a shield survives and tied ballots resolve in a runoff', () => {
  const game = setup(6)
  reveal(game)
  const wolf = game.players.find(seat => seat.role === 'Werewolf')
  const protector = game.players.find(seat => seat.role === 'Protector')
  const loyalist = game.players.find(seat => seat.role === 'Loyalist')
  for (const player of [wolf, protector]) {
    game.submit(player.token, game.revision, 0, null)
    game.submit(player.token, game.revision, 1, loyalist.id)
  }
  expire(game)
  assert.equal(game.living.length, 6)
  game.advance(game.revision)
  game.submit(wolf.token, game.revision, 0, loyalist.id)
  game.submit(protector.token, game.revision, 0, wolf.id)
  expire(game)
  assert.equal(game.phase, 'runoff')
  game.submit(protector.token, game.revision, 0, wolf.id)
  expire(game)
  assert.equal(game.winner, 'Loyalists')
})
