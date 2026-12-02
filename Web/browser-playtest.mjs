import assert from 'node:assert/strict'
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises'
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
const screenshots = process.env.PLAYTEST_SCREENSHOTS
if (screenshots) await mkdir(screenshots, { recursive: true })
async function capture(tab, name) {
  if (screenshots) await tab.screenshot({ path: join(screenshots, name + '.png'), fullPage: true })
}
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

  async function page(manual = false) {
    const context = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
    const tab = await context.newPage()
    await tab.goto(manual ? root : root + '/?room=' + code)
    return tab
  }

  async function joinSeats(count) {
    return Promise.all(Array.from({ length: count }, async (_, index) => {
      const tab = await page(index === 0)
      const name = index === 0 ? 'Alexandria Montgomery-Sutherland' : 'Player ' + (index + 1)
      if (index === 0) {
        await capture(tab, '01-manual-join')
        await tab.getByLabel('Room code').fill(code)
      }
      await tab.getByLabel('Display name').fill(name)
      await tab.getByRole('button', { name: 'Join game' }).click()
      await tab.getByText('Waiting for the host').waitFor()
      return { tab, name }
    }))
  }

  async function reveal(seats) {
    await command('start')
    await phase('reveal')
    await Promise.all(seats.map(async seat => {
      const heading = await seat.tab.getByRole('heading', { name: /Your role is/ }).innerText()
      seat.role = heading.includes('Werewolf') ? 'werewolf' : 'loyalist'
      if (seat.role !== 'werewolf') assert.equal(await seat.tab.getByText('Packmates:').count(), 0)
      const button = await seat.tab.getByRole('button', { name: 'Ready' }).boundingBox()
      assert.ok(button.height >= 44)
    }))
    const wolf = seats.find(seat => seat.role === 'werewolf')
    const loyalist = seats.find(seat => seat.role === 'loyalist')
    await capture(wolf.tab, '03-private-werewolf')
    await capture(loyalist.tab, '04-private-loyalist')
    const first = seats[0]
    await first.tab.getByRole('button', { name: 'Ready' }).click()
    await first.tab.getByText('You’re ready. Waiting for the village.').waitFor()
    assert.equal(await first.tab.getByRole('heading', { name: /Your role is/ }).count(), 0)
    const portrait = await first.tab.locator('.character h3').innerText()
    await capture(first.tab, '05-ready-character')
    await first.tab.goto(root + '/?room=' + code)
    await first.tab.getByText('You’re ready. Waiting for the village.').waitFor()
    assert.equal(await first.tab.locator('.character h3').innerText(), portrait)
    await until(async () => (await snap())?.room.readyCount === 1)
    await Promise.all(seats.slice(1).map(seat => seat.tab.getByRole('button', { name: 'Ready' }).click()))
    let shared = await phase('introductions')
    for (let index = 0; index < seats.length; index++) {
      const publicSeat = shared.room.seats[index]
      assert.equal(shared.room.introductionIndex, index)
      assert.equal(shared.room.roles, undefined)
      const player = seats.find(seat => seat.name === publicSeat.name)
      await player.tab.getByRole('heading', { name: publicSeat.character.name }).first().waitFor()
      assert.equal(await player.tab.locator('section .character h3').innerText(), publicSeat.character.name)
      await command('opening:' + shared.room.revision)
      const revision = shared.room.revision
      shared = await until(async () => {
        const snapshot = await snap()
        return snapshot?.room.revision > revision ? snapshot : null
      })
    }
    assert.equal(shared.room.phase, 'openingRoundtable')
    assert.equal(shared.room.deadline, undefined)
    assert.equal(shared.room.speaker, undefined)
    assert.deepEqual(shared.room.votes, [])
    assert.match(shared.cue, /What did you notice/)
    const observations = await Promise.all(seats.map(async seat => {
      await seat.tab.getByRole('heading', { name: 'What did you notice?' }).waitFor()
      assert.equal(await seat.tab.getByRole('button').count(), 0)
      if (seat.role === 'werewolf') {
        await seat.tab.getByRole('heading', { name: 'The floor is open' }).waitFor()
        assert.equal(await seat.tab.getByRole('img').count(), 0)
        return null
      }
      return seat.tab.locator('section h2').innerText()
    }))
    assert.equal(new Set(observations.filter(Boolean)).size, seats.length - 1)
    await capture(loyalist.tab, '06-roundtable-clue')
    await capture(wolf.tab, '07-roundtable-wolf')
    await first.tab.locator('summary').click()
    await capture(first.tab, '08-village-profiles')
    await command('opening:' + shared.room.revision)
    await phase('firstChoice')
  }

  async function pick(seat, name) {
    await seat.tab.getByRole('button', { name, exact: true }).click()
    await seat.tab.getByRole('button', { name: /^Lock in/ }).click()
  }
  const count = process.argv[3] === 'quick' ? 4 : 6
  const seats = await joinSeats(count)
  await capture(seats[0].tab, '02-lobby')
  await reveal(seats)
  const wolf = seats.find(seat => seat.role === 'werewolf')
  const others = seats.filter(seat => seat !== wolf)
  await phase('firstChoice')
  await wolf.tab.getByRole('heading', { name: 'Choose an attack target' }).waitFor()
  await pick(wolf, 'Skip / abstain')
  await wolf.tab.getByText(/Choice locked in/).waitFor()
  await wolf.tab.reload()
  await wolf.tab.getByText(/Choice locked in/).waitFor()
  assert.equal((await snap()).room.phase, 'firstChoice')
  const recovered = await page()
  await recovered.getByRole('button', { name: 'Rejoin existing seat' }).click()
  await recovered.getByRole('button', { name: wolf.name, exact: true }).click()
  await recovered.getByText(/Waiting for the host to approve/).waitFor()
  await command('deny')
  await recovered.getByText(/host declined/).waitFor()
  await recovered.getByRole('button', { name: wolf.name, exact: true }).click()
  await recovered.getByText(/Waiting for the host to approve/).waitFor()
  await command('approve')
  await recovered.getByText(/Choice locked in/).waitFor()
  await wolf.tab.getByRole('button', { name: 'Back to join' }).waitFor()
  await wolf.tab.context().close()
  wolf.tab = recovered
  await Promise.all(others.map(seat => pick(seat, 'Skip / abstain')))
  await phase('finalChoice')
  await Promise.all(seats.map(seat => pick(seat, 'Skip / abstain')))
  await phase('suspicion')
  await Promise.all(seats.map(seat => pick(seat, 'Skip / abstain')))
  await phase('speaker')
  await Promise.all(seats.map(seat => pick(seat, 'No preference')))
  await phase('announcement')
  await command('continue')
  await phase('discussion')
  await command('vote')
  await phase('ballot')
  await Promise.all(others.map(seat => pick(seat, wolf.name)))
  await pick(wolf, 'Skip / abstain')
  const result = await phase('result')
  assert.equal(result.room.winner, 'loyalists')
  await wolf.tab.getByRole('heading', { name: 'You were banished' }).waitFor()
  await command('continue')
  await phase('finished')
  await command('start')
  await phase('reveal')
  await Promise.all(seats.map(seat => seat.tab.getByRole('heading', { name: /Your role is/ }).waitFor()))
  console.log('Untimed match, lock-in, refresh, approved/denied recovery, elimination and rematch passed.')
} finally {
  await browser.close()
}
