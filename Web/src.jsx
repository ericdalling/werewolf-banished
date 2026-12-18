import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './style.css'

const initialCode = new URLSearchParams(location.search).get('room') || ''
const seatKey = code => 'banished-seat:' + (code || 'manual')
const key = seatKey(initialCode)
const openingPhases = ['reveal', 'introductions', 'openingRoundtable']
const roleNames = { werewolf: 'Werewolf', decoy: 'Werewolf · Decoy', protector: 'Protector', loyalist: 'Loyalist', holdout: 'Loyalist · Holdout', minion: 'Minion' }

function Illustration({ atlas, tile, columns, rows, label, wide = false }) {
  const style = {
    backgroundImage: `url(/art/${atlas}.webp)`,
    backgroundSize: `${columns * 100}% ${rows * 100}%`,
    backgroundPosition: `${tile % columns * 100 / (columns - 1)}% ${Math.floor(tile / columns) * 100 / (rows - 1)}%`,
  }
  return <div className={wide ? 'art wide' : 'art'} style={style} role={label ? 'img' : undefined}
    aria-label={label} aria-hidden={label ? undefined : true} />
}

function Portrait({ character, label }) {
  return <Illustration atlas={character.id < 10 ? 'village-portraits-01-10' : 'village-portraits-11-20'}
    tile={character.id % 10} columns={5} rows={2} label={label} />
}

function DawnClues({ clues }) {
  return clues.map((clue, index) => <article className="dawn-clue" key={clue.observation}>
    <h2>{index ? 'A closer look' : 'Observation'}</h2>
    {!index && <p className="observation-event">{clue.event}</p>}
    <div className="clue-art">{clue.illustrations.map(art =>
      <Illustration key={art.description} atlas={art.atlas} tile={art.tile} columns={3}
        rows={art.atlas === 'village-scenes' ? 2 : 3} wide={art.atlas === 'village-scenes'} label={art.description} />)}</div>
    <p className="observation-detail">{clue.observation}</p>
  </article>)
}

function Character({ seat }) {
  const { character } = seat
  return <article className="character">
    <Portrait character={character} label={`${character.name} portrait`} />
    <div><h3>{character.name}</h3><p>“{character.introduction}”</p><p className="seat-name">{seat.name}</p></div>
  </article>
}
const roleHelp = {
  minion: 'You win or lose with the Werewolves. They do not know who you are. Bluff, discuss and vote to help them. You have no attack or save ability.',
  werewolf: 'Help the pack win while keeping your allegiance secret.',
  decoy: 'Help the pack win while keeping your allegiance secret. Packmates see you as a Werewolf.',
  protector: 'You can protect one player every night. You may choose yourself, but you can’t shield the same person two nights in a row.',
  loyalist: 'Find and banish the Werewolves through discussion and voting.',
  holdout: 'Help the village find the Werewolves. If banished, you can vote once on a later regular ballot.'
}
function actionHelp(phase, role) {
  switch (phase) {
    case 'firstChoice':
      if (role === 'werewolf' || role === 'decoy') return {
        title: 'Choose an attack target', detail: 'The pack attacks the player with the most locked picks. A tie is decided at random.'
      }
      if (role === 'protector') return {
        title: 'Protect a player', detail: 'Choose someone to shield from tonight’s attack, or skip. You can shield yourself, but not the same person two nights in a row.'
      }
      return { title: 'Who should speak first?', detail: 'This is a speaking nomination, not protection. You can invite someone to speak at dawn, or skip. They can pass.' }
    case 'ballot': return {
      title: 'Who should be banished?', detail: 'This is the binding vote, not a speaking nomination. Your vote is private. The player with the most votes is banished and their team is revealed. A tie for first goes to a runoff.'
    }
    case 'runoff': return {
      title: 'Runoff vote', detail: 'Your runoff vote is private. Only players tied in the first vote can be banished. If there’s another tie or everyone abstains, nobody is banished.'
    }
    default: return null
  }
}

async function request(path, body) {
  const response = await fetch('/api/' + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  const data = await response.json()
  if (!response.ok) throw new Error(data.error)
  return data
}

function mergeView(current, next) {
  if (!current) return next
  if (current.room.revision > next.room.revision) return current
  if (current.room.revision === next.room.revision &&
    ((current.submitted && !next.submitted) || current.pickVersion > next.pickVersion)) return current
  return next
}

function Controller() {
  const [token, setToken] = useState(() => localStorage.getItem(key) || '')
  const [recoverySeats, setRecoverySeats] = useState(null)
  const [recoveryID, setRecoveryID] = useState('')
  const [roomCode, setRoomCode] = useState(initialCode)
  const [view, setView] = useState(null)
  const [error, setError] = useState('')
  const [connection, setConnection] = useState('')
  const [busy, setBusy] = useState(false)
  const [selection, setSelection] = useState(() => { try { return JSON.parse(sessionStorage.getItem(key + ':selection')) } catch { return null } })
  useEffect(() => { if (selection) sessionStorage.setItem(key + ':selection', JSON.stringify(selection)); else sessionStorage.removeItem(key + ':selection') }, [selection])
  const room = view?.room
  const night = room?.phase === 'firstChoice'
  const dawn = ['announcement', 'discussion'].includes(room?.phase)
  const wolf = view?.role === 'werewolf' || view?.role === 'decoy'
  const selected = night ? view.pendingPick ?? null
    : selection && room && selection.revision === room.revision ? selection.target : null
  const name = id => id === 0 ? 'No preference' : room?.seats.find(seat => seat.id === id)?.name
  const selectToken = value => {
    setRecoveryID('')
    setRecoverySeats(null)
    if (value) {
      localStorage.setItem(seatKey(roomCode), value)
      if (roomCode !== initialCode) {
        const url = new URL(location.href)
        url.searchParams.set('room', roomCode)
        history.replaceState(null, '', url)
      }
    } else {
      localStorage.removeItem(seatKey(roomCode))
    }
    setView(null)
    setSelection(null)
    setToken(value)
  }

  useEffect(() => {
    if (!token) return
    let active = true
    let timer
    async function poll() {
      try {
        const next = await request('view', { token })
        if (active) {
          setView(current => mergeView(current, next))
          setConnection('')
        }
      } catch (failure) {
        if (active) setConnection(failure.message)
      } finally {
        if (active) timer = setTimeout(poll, 600)
      }
    }
    poll()
    return () => { active = false; clearTimeout(timer) }
  }, [token])

  useEffect(() => {
    if (!recoveryID) return
    let active = true
    let timer
    async function pollRecovery() {
      try {
        const result = await request('recovery-status', { recoveryID })
        if (!active) return
        if (result.status === 'approved') { selectToken(result.token); setError(''); return }
        if (result.status === 'denied') { setRecoveryID(''); setError('The host declined your request.'); return }
      } catch (failure) { if (active) setError(failure.message) }
      if (active) timer = setTimeout(pollRecovery, 1000)
    }
    pollRecovery()
    return () => { active = false; clearTimeout(timer) }
  }, [recoveryID])

  async function findSeat() {
    try { setRecoverySeats(await request('recovery-seats', { roomCode })); setError('') }
    catch (failure) { setError(failure.message) }
  }

  async function recoverSeat(seat) {
    setBusy(true)
    try {
      const result = await request('recovery-request', { roomCode, seat: Number(seat) })
      setRecoveryID(result.id)
      setError('')
    } catch (failure) { setError(failure.message) }
    finally { setBusy(false) }
  }

  async function join(event) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    const existing = localStorage.getItem(seatKey(roomCode))
    if (existing) { selectToken(existing); setError(''); return }
    setBusy(true)
    try {
      const result = await request('join', { name: form.get('name'), roomCode })
      selectToken(result.token)
      setError('')
    } catch (failure) {
      setError(failure.message)
    } finally {
      setBusy(false)
    }
  }

  async function act(path, target) {
    setBusy(true)
    try {
      const next = await request(path, { token, revision: room.revision, target })
      setView(current => mergeView(current, next))
      setError('')
    } catch (failure) {
      setError(failure.message)
    } finally {
      setBusy(false)
    }
  }

  const submit = target => act('action', target)
  const choose = target => night ? act('night-pick', target) : setSelection({ revision: room.revision, target })

  if (!token) return <main>
    <header><span>Werewolf: Banished</span></header>
    <h1>Join the village</h1>
    <Illustration atlas="village-scenes" tile={0} columns={3} rows={2} wide />
    <form onSubmit={join}>
      <label>Room code<input name="roomCode" inputMode="numeric" required value={roomCode} onChange={event => setRoomCode(event.target.value)} /></label>
      <label>Display name<input name="name" maxLength="40" required autoComplete="nickname" /></label>
      <button disabled={busy || !!recoveryID}>Join game</button>
    </form>
    {!recoveryID && <button disabled={busy} onClick={findSeat}>Rejoin existing seat</button>}
    {!recoveryID && recoverySeats?.map(seat => <button key={seat.id} disabled={busy} onClick={() => recoverSeat(seat.id)}>{seat.name}</button>)}
    {recoveryID && <p role="status">Waiting for the host to approve your reconnection.</p>}
    {error && <p role="alert">{error}</p>}
  </main>

  const me = room?.seats.find(seat => seat.id === view.id)
  const eliminated = me?.alive === false
  const opening = room && openingPhases.includes(room.phase)
  const action = view && (!eliminated || view.canAct || view.submitted) ? actionHelp(room.phase, view.role) : null
  const title = action?.title
  const voting = room?.phase === 'ballot' || room?.phase === 'runoff'

  return <main>
    <header><span>Werewolf: Banished</span><span>Room {roomCode}</span></header>
    {!view && !connection && <p role="status">Connecting to your seat…</p>}
    {connection && <p role="status">{connection}</p>}
    {room?.paused ? <p>Game paused</p> : view && <>
      {eliminated && <section role="status"><h2>{view.elimination === 'nightAttack' ? 'You were eliminated overnight' : view.elimination === 'banishment' ? 'You were banished' : 'You are a spectator'}</h2><p>{view.canAct ? 'Your remaining special ability is available below.' : 'You can still watch the village play.'}</p></section>}
      {room.phase === 'lobby' && <section>
        <h1>Village lobby</h1>
        <Illustration atlas="village-scenes" tile={0} columns={3} rows={2} wide />
        <h2>You’re in, {me.name}!</h2><p role="status">Waiting for the host to start.</p>
        <ul className="roster">{room.seats.map(seat => <li key={seat.id}>{seat.name}{seat.id === view.id && <span>You</span>}</li>)}</ul>
      </section>}
      {room.phase === 'reveal' && !view.ready && <section>
        <p className="eyebrow">Private · Secret role</p>
        <Illustration atlas="roles-and-clues" tile={view.role === 'werewolf' || view.role === 'decoy' ? 1 : 0}
          columns={3} rows={3} label={`${roleNames[view.role]} team illustration`} />
        <h1>Your role is {roleNames[view.role]}</h1>
        {view.role === 'protector' && <p className="eyebrow">Team: Loyalists</p>}
        <p>{roleHelp[view.role]}</p>
        {view.knownWerewolves?.length > 0 && <p>Werewolves you secretly know: {view.knownWerewolves.map(name).join(', ')}</p>}
        {view.pack.length > 0 && <p>Packmates: {view.pack.map(id => `${name(id)} (Werewolf)`).join(', ')}</p>}
        <button className="primary" disabled={busy || !!connection} onClick={() => submit(null)}>{busy ? 'Getting ready…' : 'Ready'}</button>
      </section>}
      {view.ready && ['reveal', 'introductions'].includes(room.phase) && <section>
        <p className="eyebrow">Public · Character card</p>
        <h1>Your village character</h1>
        <p role="status">{room.phase === 'reveal' ? 'You’re ready. Waiting for the village.' : 'Share your introduction, ask someone to read it, or pass.'}</p>
        <Character seat={me} />
      </section>}
      {room.phase === 'openingRoundtable' && <section>
        <p className="eyebrow">Private · Opening roundtable</p>
        <h1>What did you notice?</h1>
        {view.clue && <DawnClues clues={[view.clue]} />}
        <p>Compare who was nearby and who had a clear view. Being there isn’t proof.</p>
        <p>You can volunteer, ask someone a question, or listen.</p>
      </section>}
      {dawn && <section className="dawn">
        <p className="eyebrow">Dawn {room.round}</p>
        <h1>{room.speaker ? (view.canPassInvitation ? 'Would you like to open?' : `${name(room.speaker)} is invited to open`) : 'The floor is open'}</h1>
        <p>Share what you noticed, ask a question, or listen. Speaking is optional.</p>
        {view.canPassInvitation && <button disabled={busy || !!connection} onClick={() => act('pass-invitation')}>Pass</button>}
        {!!view.dawnClues.length && <><p className="eyebrow">Private observations</p><DawnClues clues={view.dawnClues} /></>}
      </section>}
      {title && <section className="action">
        <p className="eyebrow">Private · {night ? `Night ${room.round}` : `Round ${room.round} · Vote`} · {roleNames[view.role]}</p>
        <h1>{title}</h1>
        <p>{action.detail}</p>
        {night && wolf && <aside className="pack-panel" aria-label="Private live pack counts">
          <strong>Live pack picks</strong>
          <p aria-live="polite">{view.packCounts.length > 0
            ? view.packCounts.map(pick => `${name(pick.id)}: ${pick.count}`).join(' · ')
            : 'No targets selected yet.'}</p>
          <p>Only locked choices count toward the attack.</p>
        </aside>}
        {night && (view.canLookCloser || view.bonusQueued) &&
          <button className="look-closer" disabled={busy || !!connection || view.bonusQueued}
            onClick={() => act('look-closer')}>
            {view.bonusQueued ? 'Extra clue queued for dawn' : 'Look Closer'}
          </button>}
        {!view.submitted && <>
          <p>{voting && view.targets.includes(0) ? 'Pick a player or choose Skip / abstain to cast no vote. You can change your choice before locking it in.' : 'Choose privately, then lock in. You can change your selection until you lock it.'}</p>
          <div className="lock-panel">
            {selected !== null && <span>Selected · {voting && selected === 0 ? 'Abstain' : name(selected)}</span>}
            <button className="primary" disabled={selected === null || !view.targets.includes(selected) || !view.canAct || busy || !!connection}
              onClick={() => submit(selected)}>Lock In</button>
          </div>
          <div className="choices">
            {view.targets.map(id => {
              const seat = room.seats.find(seat => seat.id === id)
              return <button className="target" key={id} aria-pressed={selected === id} disabled={!view.canAct || busy || !!connection} onClick={() => choose(id)}>
                {seat ? <><Portrait character={seat.character} /><span>{seat.name}<small>{seat.character.name}</small></span></>
                  : 'Skip / abstain'}
              </button>
            })}
          </div>
        </>}
      </section>}
      {!opening && !eliminated && view.role && !room.winner && <details key={`${view.id}:${room.phase}:${room.round}`}>
        <summary>Review your secret role</summary>
        <h2>Your role is {roleNames[view.role]}</h2>
        <p>{roleHelp[view.role]}</p>
        {view.role === 'minion' && view.knownWerewolves?.length > 0 && <p>Werewolves you secretly know: {view.knownWerewolves.map(name).join(', ')}</p>}
      </details>}
      {!opening && view.submitted && <p className="lock-status" role="status">Choice locked in. {night && view.role === 'protector' ? (view.choice === 0 ? 'You skipped protection tonight.' : 'Your protection choice is private.') : voting ? (view.choice === 0 ? 'You abstained. No vote was cast.' : 'Your vote was recorded. Waiting for the other votes.') : 'Waiting for the next step.'}</p>}
      {!dawn && !!view.dawnClues.length && <details>
        <summary>Review your private observations</summary>
        <DawnClues clues={view.dawnClues} />
      </details>}
      {view.ready && room.phase !== 'reveal' && room.phase !== 'lobby' && <details>
        <summary>Village profiles</summary>
        <div className="profiles">{room.seats.map(seat => <Character key={seat.id} seat={seat} />)}</div>
      </details>}
      {room.winner && <section aria-label="Match winner">
        {room.phase === 'finished' && <Illustration atlas="village-scenes" tile={5} columns={3} rows={2} wide />}
        <h2>{room.winner === 'werewolves' ? 'Werewolves' : 'Loyalists'} win</h2>
        {room.phase === 'finished' && view.role === 'minion' && <p>{room.winner === 'werewolves' ? 'You win with the Werewolves.' : 'You lose with the Werewolves.'}</p>}
        {room.phase === 'finished' && <p>The host can start a rematch with the same players.</p>}
      </section>}
      <p>To reconnect, scan the host QR code again.</p>
    </>}
    {error && <p role="alert">{error}</p>}
    {connection && <button onClick={() => selectToken('')}>Back to join</button>}
  </main>
}
createRoot(document.getElementById('root')).render(<Controller />)
