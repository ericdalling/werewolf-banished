import assert from 'node:assert/strict'
import { setTimeout } from 'node:timers/promises'

const url = 'http://127.0.0.1:18765'
for (let attempt = 0; ; attempt++) {
  try {
    if ((await fetch(url)).ok) break
  } catch (error) {
    if (attempt === 99) throw error
  }
  assert.ok(attempt < 99, 'Local host did not become ready')
  await setTimeout(100)
}

async function send(path, body) {
  const response = await fetch(url + path, { method: 'POST', body })
  assert.equal(response.status, 200)
  return response
}

const tokens = await Promise.all(Array.from({ length: 20 }, async (_, index) =>
  (await send('/join', 'Player ' + (index + 1))).text()))
assert.equal(new Set(tokens).size, 20)
await send('/start', '')
const views = await Promise.all(tokens.map(async token => (await send('/view', token)).json()))
assert.equal(new Set(views.map(view => view.id)).size, 20)
assert.equal(views.filter(view => ['werewolf', 'decoy'].includes(view.role)).length, 5)
assert.equal(views.filter(view => view.pack.length === 4).length, 5)
assert.ok(views.every(view => view.room.roles === undefined && view.room.seats.length === 20))
const publicView = await (await fetch(url)).json()
assert.equal(publicView.roles, undefined)
assert.equal((await fetch(url + '/view', { method: 'POST', body: 'invalid' })).status, 400)
console.log('Twenty concurrent HTTP controllers received unique seats and private views.')
