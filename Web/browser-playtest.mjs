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
      seat.role = heading.replace('Your role is ', '')
      if (seat.role !== 'werewolf') assert.equal(await seat.tab.getByText('Packmates:').count(), 0)
    }))
    await Promise.all(seats.map(seat => seat.tab.getByRole('button', { name: 'Ready' }).click()))
  }

  async function pick(seat, name) {
    await seat.tab.getByRole('button', { name, exact: true }).click()
    await seat.tab.getByRole('button', { name: /^Lock in/ }).click()
  }
  const count = process.argv[3] === 'quick' ? 4 : 6
  const seats = await joinSeats(count)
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
