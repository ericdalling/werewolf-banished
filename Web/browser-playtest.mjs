import assert from 'node:assert/strict'
import { readFile, rename, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { chromium } from 'playwright'

const dir = process.argv[2]
async function until(read, timeout = 30_000) {
  const deadline = Date.now() + timeout
  while (Date.now() < deadline) {
    const value = await read()
    if (value) return value
    await delay(150)
  }
  throw new Error('Timed out waiting for playtest state')
}

const code = await until(() => readFile(join(dir, 'room-code'), 'utf8').catch(() => null))
const root = 'http://127.0.0.1:8765'
const browser = await chromium.launch()
try {
  const snap = () => readFile(join(dir, 'snapshot.json'), 'utf8').then(JSON.parse).catch(() => null)
  const phase = (expected, timeout) => until(async () => {
    const snapshot = await snap()
    return snapshot?.room.phase === expected ? snapshot : null
  }, timeout)
  const command = async value => {
    await writeFile(join(dir, 'next'), value)
    await rename(join(dir, 'next'), join(dir, 'command'))
  }

  async function page() {
    const context = await browser.newContext()
    const tab = await context.newPage()
    await tab.goto(root + '/?room=' + code)
    return tab
  }

  async function joinSeats(count) {
    return Promise.all(Array.from({ length: count }, async (_, index) => {
      const tab = await page()
      const name = 'Player ' + (index + 1)
      await tab.getByLabel('Display name').fill(name)
      await tab.getByRole('button', { name: 'Join or rejoin' }).click()
      await tab.getByText('Waiting for the host').waitFor()
      return { tab, name }
    }))
  }

  async function reveal(seats) {
    await command('start')
    await phase('reveal')
    await Promise.all(seats.map(async seat => {
      const heading = await seat.tab.getByRole('heading', { name: /Your role is/ }).innerText()
      seat.role = heading.replace('Your role is ', '')
      if (seat.role !== 'werewolf') assert.equal(await seat.tab.getByText('Packmates:').count(), 0)
    }))
    await Promise.all(seats.map(seat => seat.tab.getByRole('button', { name: 'Ready' }).click()))
  }

  const pick = (seat, name) => seat.tab.getByRole('button', { name, exact: true }).click()
  if (process.argv[3] === 'quick') {
    const quick = await joinSeats(4)
    await reveal(quick)
    const wolf = quick.find(seat => seat.role === 'werewolf')
    assert.ok(wolf)
    const others = quick.filter(seat => seat !== wolf)
    await pick(others[0], wolf.name)
    await others[0].tab.getByText('Choice submitted').waitFor()
    await others[0].tab.reload()
    await others[0].tab.getByText('Choice submitted').waitFor()
    const opening = await phase('announcement')
    assert.match(opening.cue, /opening poll/i)
    const vote = await phase('ballot', 130_000)
    assert.equal(vote.room.seats.filter(seat => seat.alive).length, 4)
    assert.equal(vote.room.victim, undefined)

    await Promise.all([
      pick(wolf, others[0].name), pick(others[1], others[0].name),
      pick(others[0], wolf.name), pick(others[2], wolf.name),
    ])
    await phase('runoff')
    await others[0].tab.getByText('Private rejoin code', { exact: true }).click()
    const token = await others[0].tab.locator('code').innerText()
    const recovered = await page()
    await recovered.getByLabel('Private rejoin code').fill(token)
    await recovered.getByRole('button', { name: 'Join or rejoin' }).click()
    await recovered.getByRole('heading', { name: /Runoff/ }).waitFor()
    await others[0].tab.context().close()
    others[0].tab = recovered
    await Promise.all(others.map(seat => pick(seat, wolf.name)))
    const finish = await phase('finished', 50_000)
    assert.equal(finish.room.winner, 'loyalists')
    const originalSeats = finish.room.seats.map(seat => seat.id)
    await command('start')
    const rematch = await phase('reveal')
    assert.deepEqual(rematch.room.seats.map(seat => seat.id), originalSeats)
    await Promise.all(quick.map(seat => seat.tab.getByRole('heading', { name: /Your role is/ }).waitFor()))
    console.log('Quick Play, runoff, refresh, private rejoin, and rematch passed.')

  } else {
    const standard = await joinSeats(6)
    await reveal(standard)
    const attacker = standard.find(seat => seat.role === 'werewolf')
    const protector = standard.find(seat => seat.role === 'protector')
    const victim = standard.find(seat => seat.role === 'loyalist')
    assert.ok(attacker && protector && victim)
    assert.equal((await phase('suspicion')).room.seats.length, 6)
    await pick(victim, attacker.name)
    await phase('firstChoice')
    await Promise.all([
      attacker.tab.getByRole('heading', { name: 'Choose an attack target' }).waitFor(),
      protector.tab.getByRole('heading', { name: 'Choose a player to shield' }).waitFor(),
    ])
    await Promise.all([pick(attacker, victim.name), pick(protector, protector.name)])
    await Promise.all([attacker, protector].map(seat => seat.tab.getByText('Choice submitted').waitFor()))
    await phase('finalChoice')
    await attacker.tab.getByText(/First picks:/).waitFor()
    assert.equal(await protector.tab.getByText(/First picks:/).count(), 0)
    await Promise.all([pick(attacker, victim.name), pick(protector, protector.name)])
    await phase('speaker')
    await pick(attacker, 'No preference')
    const announcement = await phase('announcement')
    assert.match(announcement.cue, /was killed/)
    assert.equal(announcement.room.seats.find(seat => seat.name === victim.name).alive, false)
    await phase('discussion')
    const standardVote = await phase('ballot', 130_000)
    assert.match(standardVote.cue, /banishment vote/i)
    await Promise.all(standard.filter(seat => seat !== attacker && seat !== victim).map(seat => pick(seat, attacker.name)))
    const standardFinish = await phase('finished', 50_000)
    assert.equal(standardFinish.room.winner, 'loyalists')
    console.log('Standard Play passed all four input windows and completed a match.')
  }
} finally {
  await browser.close()
}
