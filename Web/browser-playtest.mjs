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

  async function reopenFromHostQR(seat) {
    const oldTab = seat.tab
    const reopened = await oldTab.context().newPage()
    reopened.on('pageerror', error => console.error(error))
    await reopened.goto(root + '/?room=' + code)
    await oldTab.close()
    seat.tab = reopened
    return reopened
  }

  async function page(manual = false) {
    const context = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
    const tab = await context.newPage()
    tab.on('pageerror', error => console.error(error))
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

  async function reveal(seats, isRematch = false, useMinion = false, alreadyStarted = false) {
    if (!alreadyStarted) await command(useMinion ? 'start-minion' : 'start')
    await phase('reveal')
    await Promise.all(seats.map(async seat => {
      const heading = await seat.tab.getByRole('heading', { name: /Your role is/ }).innerText()
      if (isRematch) assert.equal(await seat.tab.locator('.dawn-clue').count(), 0)
      seat.role = heading.includes('Werewolf') ? 'werewolf' : heading.includes('Protector') ? 'protector' : heading.includes('Holdout') ? 'holdout' : heading.includes('Minion') ? 'minion' : 'loyalist'
      if (seat.role !== 'werewolf') assert.equal(await seat.tab.getByText('Packmates:').count(), 0)
      const button = await seat.tab.getByRole('button', { name: 'Ready' }).boundingBox()
      assert.ok(button.height >= 44)
    }))
    const wolf = seats.find(seat => seat.role === 'werewolf')
    const loyalist = seats.find(seat => seat.role === 'loyalist')
    if (useMinion) {
      const minion = seats.find(seat => seat.role === 'minion')
      assert.ok(minion)
      assert.equal(seats.filter(seat => seat.role === 'minion').length, 1)
      const resumed = await reopenFromHostQR(minion)
      await resumed.getByText('Werewolves you secretly know: ' + wolf.name, { exact: true }).waitFor()
      for (const seat of seats.filter(seat => seat !== minion)) {
        assert.equal(await seat.tab.getByText(/Werewolves you secretly know/).count(), 0)
      }
      assert.equal(await wolf.tab.getByText('Packmates:').count(), 0)
      assert.equal((await snap()).room.roles, undefined)
    }
    if (!isRematch) await capture(wolf.tab, '03-private-werewolf')
    if (!isRematch) await capture(loyalist.tab, '04-private-loyalist')
    const first = seats[0]
    await first.tab.getByRole('button', { name: 'Ready' }).click()
    await first.tab.getByText('You’re ready. Waiting for the village.').waitFor()
    assert.equal(await first.tab.getByRole('heading', { name: /Your role is/ }).count(), 0)
    const portrait = await first.tab.locator('.character h3').innerText()
    if (!isRematch) await capture(first.tab, '05-ready-character')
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
      const card = seat.tab.locator('.dawn-clue')
      await card.getByRole('heading', { name: 'Observation', exact: true }).waitFor()
      assert.equal(await card.getByRole('img').count(), 1)
      return card.locator('.observation-detail').innerText()
    }))
    assert.equal(new Set(observations).size, 2)
    const names = shared.room.seats.map(seat => seat.character.name)
    const leads = [...new Set(observations)].map(text => names.filter(name => text.includes(name)))
    assert.ok(leads.every(group => group.length >= 3))
    const overlap = leads[0].filter(name => leads[1].includes(name))
    assert.equal(overlap.length, 2)
    const wolves = seats.filter(seat => seat.role === 'werewolf').map(wolf =>
      shared.room.seats.find(seat => seat.name === wolf.name).character.name)
    assert.ok(wolves.some(name => overlap.includes(name)))
    assert.equal(shared.room.clue, undefined)
    if (!isRematch) await capture(loyalist.tab, '06-roundtable-clue')
    if (!isRematch) await capture(wolf.tab, '07-roundtable-wolf')
    await first.tab.getByText('Village profiles', { exact: true }).click()
    if (!isRematch) await capture(first.tab, '08-village-profiles')
    await command('opening:' + shared.room.revision)
    await phase('firstChoice')
  }

  const skip = 'Skip / abstain'
  const button = (seat, label) => seat.tab.getByRole('button', { name: label, exact: true })
  const target = (seat, name) => seat.tab.locator('.target').filter({ hasText: name })
  const lock = seat => button(seat, 'Lock In').click()
  async function pick(seat, name) {
    await target(seat, name).click()
    await lock(seat)
  }

  async function verifyHoldout(seats) {
    const holdouts = seats.filter(seat => seat.role === 'holdout')
    assert.equal(holdouts.length, 1)
    const [holdout] = holdouts
    const wolf = seats.find(seat => seat.role === 'werewolf')
    const [nightVictim, witness, otherCandidate] = seats.filter(seat => seat.role === 'loyalist')
    assert.ok(wolf && nightVictim && witness && otherCandidate)
    const ballotHeading = seat => seat.tab.getByRole('heading', { name: 'Who should be banished?', exact: true })
    const banishedHeading = () => holdout.tab.getByRole('heading', { name: 'You were banished', exact: true })

    // Banish the Holdout normally, then verify they cannot act during the next night.
    await Promise.all(seats.map(seat => pick(seat, skip)))
    await phase('discussion')
    await command('vote')
    await phase('ballot')
    await Promise.all(seats.map(seat => pick(seat, seat === holdout ? skip : holdout.name)))
    const firstResult = await phase('result')
    assert.equal(firstResult.room.banished, firstResult.room.seats.find(seat => seat.name === holdout.name).id)
    assert.equal(firstResult.room.allegiance, 'loyalists')
    assert.equal(firstResult.room.roles, undefined)
    await banishedHeading().waitFor()
    await command('continue')
    await phase('firstChoice')
    const nightTab = await reopenFromHostQR(holdout)
    await nightTab.getByRole('heading', { name: 'You were banished', exact: true }).waitFor()
    assert.equal(await button(holdout, 'Lock In').count(), 0)

    // The normal eliminated spectator has no vote; the banished Holdout does.
    await Promise.all(seats.filter(seat => seat !== holdout).map(seat =>
      pick(seat, seat.role === 'werewolf' ? nightVictim.name : skip)))
    await phase('discussion')
    await command('vote')
    await phase('ballot')
    await ballotHeading(holdout).waitFor()
    await ballotHeading(witness).waitFor()
    await reopenFromHostQR(nightVictim)
    await nightVictim.tab.getByRole('heading', { name: 'You were eliminated overnight', exact: true }).waitFor()
    assert.equal(await button(nightVictim, 'Lock In').count(), 0)
    assert.equal(await target(holdout, nightVictim.name).count(), 0)
    await capture(holdout.tab, '15-holdout-ballot')
    await pick(holdout, otherCandidate.name)
    await holdout.tab.getByText(/Choice locked in/).waitFor()
    await reopenFromHostQR(holdout)
    await holdout.tab.getByText(/Choice locked in/).waitFor()
    assert.equal(await button(holdout, 'Lock In').count(), 0)

    // The one Holdout ballot changes a single vote into a tie, then cannot vote in the runoff.
    const active = seats.filter(seat => seat !== holdout && seat !== nightVictim)
    await Promise.all(active.map(seat => pick(seat, seat === witness ? wolf.name : skip)))
    const runoff = await phase('runoff')
    assert.deepEqual(runoff.room.votes.map(vote => vote.count), [1, 1])
    await reopenFromHostQR(holdout)
    await banishedHeading().waitFor()
    assert.equal(await button(holdout, 'Lock In').count(), 0)
    await Promise.all(active.map(seat => pick(seat, skip)))
    assert.equal((await phase('result')).room.banished, undefined)

    // Spending the ability on a tied vote is final: no vote on the next regular ballot.
    await command('continue')
    await phase('firstChoice')
    await Promise.all(active.map(seat => pick(seat, skip)))
    await phase('discussion')
    await command('vote')
    await phase('ballot')
    await ballotHeading(witness).waitFor()
    await reopenFromHostQR(holdout)
    await banishedHeading().waitFor()
    assert.equal(await ballotHeading(holdout).count(), 0)
    await Promise.all(active.map(seat => pick(seat, skip)))
    assert.equal((await phase('result')).room.banished, undefined)
    // End the match through normal ballots, preserving the spent state until rematch.
    let living = active
    for (const wolfToBanish of active.filter(seat => seat.role === 'werewolf')) {
      await command('continue')
      await phase('firstChoice')
      await Promise.all(living.map(seat => pick(seat, skip)))
      await phase('discussion')
      await command('vote')
      await phase('ballot')
      await Promise.all(living.map(seat => pick(seat, seat === wolfToBanish ? skip : wolfToBanish.name)))
      await phase('result')
      living = living.filter(seat => seat !== wolfToBanish)
    }
    assert.equal((await snap()).room.winner, 'loyalists')
    await command('continue')
    const finished = await phase('finished')
    await reveal(seats, true)
    const rematch = await phase('firstChoice')
    assert.deepEqual(rematch.room.seats.map(({ id, name }) => [id, name]),
      finished.room.seats.map(({ id, name }) => [id, name]))
    assert.ok(rematch.room.seats.every(seat => seat.alive))

    // Roles may be redealt to different seats; find the new Holdout from the real controller.
    const freshHoldouts = seats.filter(seat => seat.role === 'holdout')
    assert.equal(freshHoldouts.length, 1)
    const [freshHoldout] = freshHoldouts
    const rematchTarget = seats.find(seat => seat.role === 'loyalist')
    assert.ok(rematchTarget)
    await Promise.all(seats.map(seat => pick(seat, skip)))
    await phase('discussion')
    await command('vote')
    await phase('ballot')
    await Promise.all(seats.map(seat => pick(seat, seat === freshHoldout ? skip : freshHoldout.name)))
    const rematchBanishment = await phase('result')
    assert.equal(rematchBanishment.room.banished,
      rematchBanishment.room.seats.find(seat => seat.name === freshHoldout.name).id)
    await command('continue')
    await phase('firstChoice')
    const rematchLiving = seats.filter(seat => seat !== freshHoldout)
    await Promise.all(rematchLiving.map(seat => pick(seat, skip)))
    await phase('discussion')
    await command('vote')
    await phase('ballot')
    await reopenFromHostQR(freshHoldout)
    await ballotHeading(freshHoldout).waitFor()
    await pick(freshHoldout, rematchTarget.name)
    await freshHoldout.tab.getByText(/Choice locked in/).waitFor()
    await Promise.all(rematchLiving.map(seat => pick(seat, skip)))
    const credited = await phase('result')
    assert.equal(credited.room.banished, credited.room.seats.find(seat => seat.name === rematchTarget.name).id)
    console.log('12-seat Holdout: one-use ballot, runoff exclusion, reconnect and fresh rematch ballot passed.')
  }

  const count = { quick: 4, five: 5, standard: 6, pack: 8, holdout: 12, minion: 5 }[process.argv[3]]
  assert.ok(count, "Unknown browser playtest mode")
  const seats = await joinSeats(count)
  if (process.argv[3] === 'minion') {
    await reveal(seats, false, true)
    const minion = seats.find(seat => seat.role === 'minion')
    const wolf = seats.find(seat => seat.role === 'werewolf')
    await minion.tab.getByRole('heading', { name: 'Who should speak first?', exact: true }).waitFor()
    assert.equal(await minion.tab.getByText('Live pack picks', { exact: true }).count(), 0)
    await Promise.all(seats.map(seat => pick(seat, skip)))
    await phase('discussion')
    await minion.tab.locator('.dawn-clue').first().waitFor()
    await command('vote')
    await phase('ballot')
    await reopenFromHostQR(minion)
    await minion.tab.getByRole('heading', { name: 'Who should be banished?', exact: true }).waitFor()
    const villager = seats.find(seat => seat.role === 'loyalist')
    const wolfID = (await snap()).room.seats.find(seat => seat.name === wolf.name).id
    const villagerID = (await snap()).room.seats.find(seat => seat.name === villager.name).id
    await Promise.all(seats.map(seat => pick(seat, seat === minion ? villager.name : seat === wolf ? skip : wolf.name)))
    const result = await phase('result')
    assert.equal(result.room.winner, 'loyalists')
    assert.equal(result.room.votes.find(vote => vote.id === villagerID)?.count, 1)
    assert.equal(result.room.votes.find(vote => vote.id === wolfID)?.count, 3)
    assert.equal(result.room.roles, undefined)
    await command('continue')
    const finished = await phase('finished')
    assert.equal(Object.values(finished.room.roles).filter(role => role === 'minion').length, 1)
    await minion.tab.getByText('You lose with the Werewolves.', { exact: true }).waitFor()
    await command('start')
    await phase('reveal')
    const rematch = await Promise.all(seats.map(seat => seat.tab.getByRole('heading', { name: /Your role is/ }).innerText()))
    assert.equal(rematch.filter(heading => heading === 'Your role is Minion').length, 1)
    console.log('Five-player Minion: private roster, QR rejoin, dawn clue, ordinary ballot, loss and rematch passed.')
  } else {
  await capture(seats[0].tab, '02-lobby')
  await reveal(seats)
  if (count === 12) {
    await verifyHoldout(seats)
  } else {
    const wolves = seats.filter(seat => seat.role === 'werewolf')
    const [wolf, packmate] = wolves
    const protector = seats.find(seat => seat.role === 'protector')
    const ordinary = seats.filter(seat => seat.role === 'loyalist')
    if (count === 5) {
      assert.equal(wolves.length, 1)
      assert.ok(protector)
      assert.equal(ordinary.length, 3)
      await protector.tab.getByRole('heading', { name: 'Protect a player', exact: true }).waitFor()
      for (const loyalist of ordinary) {
        await loyalist.tab.getByRole('heading', { name: 'Who should speak first?', exact: true }).waitFor()
        assert.equal(await loyalist.tab.getByRole('heading', { name: 'Protect a player', exact: true }).count(), 0)
      }
    }
    const [observer, firstTarget, secondTarget] = ordinary
    await wolf.tab.getByRole('heading', { name: 'Choose an attack target' }).waitFor()
    await observer.tab.getByRole('heading', { name: 'Who should speak first?' }).waitFor()
    assert.ok((await button(wolf, 'Lock In').boundingBox()).height >= 44)
    assert.ok(await button(wolf, 'Lock In').isDisabled())
    assert.equal(await observer.tab.getByText('Live pack picks').count(), 0)
    await button(observer, 'Look Closer').click()
    await button(observer, 'Extra clue queued for dawn').waitFor()
    assert.equal(await ordinary[1].tab.getByText('Extra clue queued for dawn').count(), 0)

    await target(wolf, firstTarget.name).click()
    if (packmate) {
      await packmate.tab.getByText(firstTarget.name + ': 1', { exact: true }).waitFor()
      await target(wolf, secondTarget.name).click()
      await packmate.tab.getByText(secondTarget.name + ': 1', { exact: true }).waitFor()
      await button(packmate, 'Look Closer').click()
      await button(packmate, 'Extra clue queued for dawn').waitFor()
      assert.equal(await packmate.tab.getByText(firstTarget.name + ': 1', { exact: true }).count(), 0)
    }
    await capture(wolf.tab, '09-night-pack-picks')
    const selected = packmate ? secondTarget.name : firstTarget.name
    await wolf.tab.goto('about:blank')
    const wolfID = (await snap()).room.seats.find(seat => seat.name === wolf.name).id
    await until(async () => (await snap())?.disconnectedSeats.includes(wolfID))
    await command('pause')
    await until(async () => (await snap())?.room.paused)
    await wolf.tab.goto(root + '/?room=' + code)
    await wolf.tab.getByText('Game paused', { exact: true }).waitFor()
    await until(async () => !(await snap())?.disconnectedSeats.includes(wolfID))
    await command('resume')
    await target(wolf, selected).and(wolf.tab.locator('[aria-pressed="true"]')).waitFor()
    const attack = count === 4 ? skip : selected
    await pick(wolf, attack)
    await wolf.tab.getByText(/Choice locked in/).waitFor()
    await capture(wolf.tab, '10-night-locked')
    await wolf.tab.reload()
    await wolf.tab.getByText(/Choice locked in/).waitFor()

    // Rescanning can open a new tab: reuse browser storage, not the old page's session state.
    const lockedRevision = (await snap()).room.revision
    const lockedTab = await reopenFromHostQR(wolf)
    await lockedTab.getByRole('heading', { name: 'Choose an attack target' }).waitFor()
    await lockedTab.getByText(/Choice locked in/).waitFor()
    assert.equal(await button(wolf, 'Lock In').count(), 0)
    const lockedRoom = (await snap()).room
    assert.equal(lockedRoom.revision, lockedRevision)
    assert.deepEqual(lockedRoom.seats.filter(seat => seat.name === wolf.name).map(seat => seat.id), [wolfID])
    assert.equal(lockedRoom.seats.length, count)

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

    if (packmate) {
      await target(packmate, secondTarget.name).click()
      await wolf.tab.getByText(secondTarget.name + ': 2', { exact: true }).waitFor()
      await target(packmate, firstTarget.name).click()
      await packmate.tab.getByText(firstTarget.name + ': 1 · ' + secondTarget.name + ': 1', { exact: false })
        .or(packmate.tab.getByText(secondTarget.name + ': 1 · ' + firstTarget.name + ': 1', { exact: false })).waitFor()
      await lock(packmate)
    }
    if (protector) await pick(protector, packmate ? skip : firstTarget.name)
    await Promise.all(ordinary.map(seat => pick(seat, wolf.name)))
    const invite = await phase('announcement')
    assert.equal(invite.room.speaker, wolfID)
    assert.match(invite.cue, /would you like to open.*pass/)
    assert.deepEqual(invite.room.suspicion, [])
    for (const field of ['pendingPick', 'packCounts', 'dawnClues', 'bonusQueued', 'nominations']) {
      assert.equal(invite.room[field], undefined)
    }
    const victim = invite.room.seats.find(seat => seat.id === invite.room.victim)?.name
    if (count === 5) {
      assert.notEqual(attack, skip, 'The wolf must attack the shielded player')
      assert.equal(attack, firstTarget.name)
      assert.equal(invite.room.seats.filter(seat => seat.alive).length, 5, 'The shield must prevent elimination')
    }
    if (packmate) assert.ok([firstTarget.name, secondTarget.name].includes(victim))
    else assert.equal(victim, undefined)
    if (victim) {
      const eliminated = seats.find(seat => seat.name === victim)
      await eliminated.tab.getByRole('heading', { name: 'You were eliminated overnight' }).waitFor()
      assert.equal(await eliminated.tab.locator('.dawn-clue').count(), 0)
      await capture(eliminated.tab, '14-overnight-elimination')
    }
    const alive = seats.filter(seat => seat.name !== victim)
    const loyalists = alive.filter(seat => seat.role !== 'werewolf')
    await wolf.tab.getByRole('heading', { name: 'Would you like to open?' }).waitFor()
    const wolfCard = wolf.tab.locator('.dawn-clue').first()
    await wolfCard.getByRole('heading', { name: 'Observation', exact: true }).waitFor()
    const wolfFact = await wolfCard.locator('.observation-detail').innerText()
    assert.equal(await wolf.tab.locator('.dawn-clue').count(), 1)
    if (packmate) await packmate.tab.locator('.dawn-clue').nth(1).waitFor()
    await observer.tab.locator('.dawn-clue').nth(1).waitFor()
    assert.equal(await observer.tab.locator('.dawn-clue').count(), 2)
    await capture(observer.tab, '11-dawn-private-clues')
    await capture(wolf.tab, '12-dawn-invitation')
    const dawnEvents = await Promise.all(alive.map(async seat => {
      const card = seat.tab.locator('.dawn-clue').first()
      await card.waitFor()
      return { event: await card.locator('.observation-event').innerText(), fact: await card.locator('.observation-detail').innerText() }
    }))
    assert.equal(new Set(dawnEvents.map(clue => clue.event)).size, 1)
    assert.equal(new Set(dawnEvents.map(clue => clue.fact)).size, 2)
    assert.equal(await loyalists.find(seat => seat !== observer).tab.locator('.dawn-clue').count(), 1)
    await button(wolf, 'Pass').click()
    const discussion = await phase('discussion')
    assert.equal(discussion.room.speaker, undefined)
    assert.match(discussion.cue, /The floor is open/)
    const dawnTab = await reopenFromHostQR(wolf)
    await dawnTab.getByRole('heading', { name: 'The floor is open' }).waitFor()
    assert.equal(await dawnTab.getByText(/Choice locked in/).count(), 0)
    await dawnTab.locator('.dawn-clue .observation-detail').waitFor()
    assert.equal(await dawnTab.locator('.dawn-clue .observation-detail').innerText(), wolfFact)
    await command('vote')
    await phase('ballot')
    const tiePeer = loyalists[0]
    await wolf.tab.getByText(/This is the binding vote, not a speaking nomination/).waitFor()
    await pick(wolf, tiePeer.name)
    await wolf.tab.getByText(/Your vote was recorded/).waitFor()
    const restoredBallot = await reopenFromHostQR(wolf)
    await restoredBallot.getByText(/Your vote was recorded/).waitFor()
    assert.equal(await button(wolf, 'Lock In').count(), 0)
    await Promise.all(alive.filter(seat => seat !== wolf).map(seat => pick(seat, seat === tiePeer ? wolf.name : skip)))
    await phase('runoff')
    await wolf.tab.getByText(/Only players tied in the first vote can be banished/).waitFor()
    await target(wolf, skip).click()
    await wolf.tab.getByText('Selected · Abstain', { exact: true }).waitFor()
    await lock(wolf)
    await wolf.tab.getByText(/You abstained. No vote was cast/).waitFor()
    await Promise.all(alive.filter(seat => seat !== wolf).map(seat => pick(seat, skip)))
    const noBanishment = await phase('result')
    assert.equal(noBanishment.room.banished, undefined)
    await command('continue')
    await phase('firstChoice')
    await observer.tab.getByRole('heading', { name: 'Who should speak first?' }).waitFor()
    assert.equal(await button(observer, 'Look Closer').count(), 0)
    if (count === 5) {
      const resumedProtector = await reopenFromHostQR(protector)
      await resumedProtector.getByRole('heading', { name: 'Protect a player', exact: true }).waitFor()
      const reminder = resumedProtector.getByText('Review your secret role', { exact: true })
      const privateRole = resumedProtector.getByRole('heading', { name: 'Your role is Protector', exact: true })
      assert.equal(await privateRole.isVisible(), false)
      await reminder.click()
      await privateRole.waitFor()
      await reminder.click()
      assert.equal(await privateRole.isVisible(), false)
      assert.equal(await target(protector, firstTarget.name).count(), 0, 'Prior shield target is not eligible on consecutive nights')
      for (const loyalist of ordinary) {
        await loyalist.tab.getByRole('heading', { name: 'Who should speak first?', exact: true }).waitFor()
        assert.equal(await loyalist.tab.getByRole('heading', { name: 'Protect a player', exact: true }).count(), 0)
      }
      await Promise.all(alive.map(seat => pick(seat, seat === wolf || seat === protector ? secondTarget.name : skip)))
      const protectedAgain = await phase('discussion')
      assert.equal(protectedAgain.room.victim, undefined)
      assert.equal(protectedAgain.room.seats.filter(seat => seat.alive).length, 5, 'A different shield must prevent elimination on night two')
    } else {
      await Promise.all(alive.map(seat => pick(seat, skip)))
      await phase('discussion')
    }
    const nextClue = observer.tab.locator('.dawn-clue').first()
    await nextClue.waitFor()
    assert.notEqual(await nextClue.locator('.observation-event').innerText(), dawnEvents[0].event)
    await command('vote')
    await phase('ballot')
    await Promise.all(alive.map(seat => pick(seat, seat === wolf ? skip : wolf.name)))
    let result = await phase('result')
    await wolf.tab.getByRole('heading', { name: 'You were banished' }).waitFor()
    await capture(wolf.tab, '13-banishment-notice')
    if (packmate) {
      assert.equal(result.room.winner, undefined)
      await command('continue')
      await phase('firstChoice')
      const spectatorTab = await reopenFromHostQR(wolf)
      const spectatorNotice = spectatorTab.getByRole('heading', { name: 'You were banished', exact: true })
      await spectatorNotice.waitFor()
      assert.equal(await button(wolf, 'Lock In').count(), 0)
      assert.equal(await spectatorTab.getByText('Live pack picks', { exact: true }).count(), 0)
      assert.equal(await spectatorTab.locator('.dawn-clue').count(), 0)
      const spectatorRoom = (await snap()).room
      assert.deepEqual(spectatorRoom.seats.filter(seat => seat.name === wolf.name).map(seat => seat.id), [wolfID])
      assert.equal(spectatorRoom.seats.length, count)
      const remaining = alive.filter(seat => seat !== wolf)
      await Promise.all(remaining.map(seat => pick(seat, skip)))
      await phase('discussion')
      assert.equal(await wolf.tab.getByRole('heading', { name: 'You were banished' }).count(), 1)
      await command('vote')
      await phase('ballot')
      await Promise.all(remaining.map(seat => pick(seat, seat === packmate ? skip : packmate.name)))
      result = await phase('result')
    }
    assert.equal(result.room.winner, 'loyalists')
    await command('continue')
    const finished = await phase('finished')
    await command('start')
    const rematch = await phase('reveal')
    const rematchRoles = await Promise.all(seats.map(seat =>
      seat.tab.getByRole('heading', { name: /Your role is/ }).innerText()))
    assert.ok(rematch.room.revision > finished.room.revision)
    assert.equal(rematch.room.readyCount, 0)
    assert.equal(rematch.room.winner, undefined)
    assert.equal(rematch.room.seats.length, count)
    assert.deepEqual(rematch.room.seats.map(({ id, name }) => [id, name]),
      finished.room.seats.map(({ id, name }) => [id, name]))
    assert.equal(rematch.room.seats.filter(seat => seat.alive).length, count)
    assert.equal(new Set(rematch.room.seats.map(seat => seat.character?.id)).size, count)
    assert.ok(rematch.room.seats.every(seat => seat.character?.id !== undefined))
    if (count === 5) {
      assert.deepEqual(rematchRoles.sort(), [
        'Your role is Loyalist',
        'Your role is Loyalist',
        'Your role is Loyalist',
        'Your role is Protector',
        'Your role is Werewolf',
      ])
    }
    // Exercise the new deal through the public opening; do not stop at role reveal.
    // reveal checks that each controller gets exactly one new-deal card whose
    // leads refer to the current portraits and narrow to the correct overlap.
    await reveal(seats, true, false, true)
    console.log(`${count}-seat opening, night, shield where applicable, dawn, runoff, victory, and rematch observation reset passed.`)
  }
  }
} finally {
  await browser.close()
}
