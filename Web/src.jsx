import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './style.css'

const key = 'banished-seat:' + (new URLSearchParams(location.search).get('room') || 'manual')
const stepLabels = { firstChoice: 'Night · Step 1 of 4', finalChoice: 'Night · Step 2 of 4', suspicion: 'Night · Step 3 of 4', speaker: 'Night · Step 4 of 4', ballot: 'Village · Banishment ballot', runoff: 'Village · Runoff ballot' }
const phaseLabels = {
  suspicion: 'Who do you suspect?',
  speaker: 'Who should speak first?',
  ballot: 'Who should be banished?',
  runoff: 'Runoff — vote to banish',
}
const choices = {
  werewolf: 'Choose an attack target',
  decoy: 'Choose an attack target',
  protector: 'Choose a player to shield',
  loyalist: 'Choose a backup suspect',
  holdout: 'Choose a backup suspect',
}

const roleHelp = {
  werewolf: 'Eliminate the loyalists while concealing your allegiance.',
  decoy: 'Help the werewolves win. Your special speaker ability can redirect the opening question once.',
  protector: 'Help the loyalists win by shielding a player from an attack.',
  loyalist: 'Find and banish the werewolves through discussion and voting.',
  holdout: 'Help the loyalists win. Your special ability allows a later ballot after banishment.'
}
function actionHelp(phase, role) {
  const wolf = role === 'werewolf' || role === 'decoy'
  switch (phase) {
    case 'suspicion': return { title: wolf ? 'Choose a player for the public suspicion poll' : 'Who do you suspect?', detail: 'This opening poll informs discussion only. It does not attack or banish anyone. Individual choices are private; totals may be shared.', button: 'Lock in suspicion' }
    case 'firstChoice':
    case 'finalChoice': {
      const final = phase === 'finalChoice'
      return { title: choices[role], detail: (wolf ? 'Choose a victim for the pack attack.' : role === 'protector' ? 'Choose whom to shield from an attack.' : 'Choose a backup suspect for the suspicion process, not a banishment.') + (final ? ' Confirm or change your earlier choice.' : ' You will have a later opportunity to confirm or change this choice.'), button: final ? 'Lock in final choice' : wolf ? 'Lock in attack choice' : role === 'protector' ? 'Lock in protection' : 'Lock in backup suspect' }
    }
    case 'speaker': return { title: phaseLabels.speaker, detail: 'Suggest who should begin the village discussion. This is not a banishment vote.', button: 'Lock in speaker choice' }
    case 'ballot': return { title: phaseLabels.ballot, detail: 'Choose whom the village should banish. Unlike the suspicion poll, this ballot can eliminate a player.', button: 'Lock in vote' }
    case 'runoff': return { title: phaseLabels.runoff, detail: 'The previous ballot was tied. Choose among the remaining candidates to resolve the tie.', button: 'Lock in runoff vote' }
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
  if (current.room.revision === next.room.revision && current.submitted && !next.submitted) {
    return { ...next, submitted: true, canAct: false, choice: current.choice }
  }
  return next
}

function Controller() {
  const [token, setToken] = useState(() => localStorage.getItem(key) || '')
  const [recoverySeats, setRecoverySeats] = useState(null)
  const [recoveryID, setRecoveryID] = useState('')
  const [roomCode, setRoomCode] = useState(() => new URLSearchParams(location.search).get('room') || '')
  const [view, setView] = useState(null)
  const [error, setError] = useState('')
  const [connection, setConnection] = useState('')
  const [busy, setBusy] = useState(false)
  const [selection, setSelection] = useState(() => { try { return JSON.parse(sessionStorage.getItem(key + ':selection')) } catch { return null } })
  useEffect(() => { if (selection) sessionStorage.setItem(key + ':selection', JSON.stringify(selection)); else sessionStorage.removeItem(key + ':selection') }, [selection])
  const room = view?.room
  const selected = selection && room && selection.revision === room.revision ? selection.target : null
  const name = id => id === 0 ? 'No preference' : room?.seats.find(seat => seat.id === id)?.name
  const selectToken = value => {
    setRecoveryID('')
    setRecoverySeats(null)
    if (value) localStorage.setItem(key, value)
    else localStorage.removeItem(key)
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

  async function submit(target) {
    setBusy(true)
    try {
      const next = await request('action', { token, revision: room.revision, target })
      setView(current => mergeView(current, next))
      setError('')
    } catch (failure) {
      setError(failure.message)
    } finally {
      setBusy(false)
    }
  }

  if (!token) return <main>
    <h1>Werewolf: Banished</h1>
    <form onSubmit={join}>
      <label>Room code<input name="roomCode" value={roomCode} onChange={event => setRoomCode(event.target.value)} /></label>
      <label>Display name<input name="name" maxLength="40" /></label>
      <button disabled={busy || !!recoveryID}>Join game</button>
    </form>
    {!recoveryID && <button disabled={busy} onClick={findSeat}>Rejoin existing seat</button>}
    {!recoveryID && recoverySeats?.map(seat => <button key={seat.id} disabled={busy} onClick={() => recoverSeat(seat.id)}>{seat.name}</button>)}
    {recoveryID && <p role="status">Waiting for the host to approve your reconnection.</p>}
    {error && <p role="alert">{error}</p>}
  </main>

  const eliminated = view && room.seats.find(seat => seat.id === view.id)?.alive === false
  const action = view && (!eliminated || view.canAct) ? actionHelp(room.phase, view.role) : null
  const title = action?.title

  return <main>
    <h1>Werewolf: Banished</h1>
    {connection && <p role="status">{connection}</p>}
    {room?.paused ? <p>Game paused</p> : view && <>
      {eliminated && <section role="status"><h2>{room.victim === view.id ? 'You were killed' : room.banished === view.id ? 'You were banished' : 'You are a spectator'}</h2><p>{view.canAct ? 'Your remaining special ability is available below.' : 'Watch the rest of the game. You no longer need to vote.'}</p></section>}
      {room.phase === 'lobby' && <p>Waiting for the host</p>}
      {room.phase === 'reveal' && <>
        <h2>Your role is {view.role}</h2>
        <p>{roleHelp[view.role]}</p>
        {view.pack.length > 0 && <p>Packmates: {view.pack.map(name).join(', ')}</p>}
        {view.role === 'decoy' && <p>Once per game, your speaker suggestion directs the opening question.</p>}
        {view.canAct && <button disabled={busy} onClick={() => submit(null)}>Ready</button>}
      </>}
      {title && <><p>Private role: {view.role} · Round {room.round} · {stepLabels[room.phase]}</p><p>{roleHelp[view.role]}</p><h2>{title}</h2><p>{action.detail}</p><p>Your individual selection is private. Choose an available option, then lock it in. {view.targets.includes(0) ? 'You may choose no preference or abstain.' : 'Choose one eligible player.'}</p></>}
      {room.phase === 'finalChoice' && Object.keys(view.firstPicks).length > 0 && <p>
        First picks: {Object.entries(view.firstPicks).map(([id, target]) => name(Number(id)) + ' → ' + name(target)).join(', ')}
      </p>}
      {title && !view.submitted && <div className="choices">
        {view.targets.map(id => <button key={id} aria-pressed={selected === id} disabled={!view.canAct || busy || !!connection} onClick={() => setSelection({ revision: room.revision, target: id })}>{id === 0 && room.phase !== 'speaker' ? 'Skip / abstain' : name(id)}</button>)}
        <button disabled={selected === null || !view.targets.includes(selected) || !view.canAct || busy || !!connection} onClick={() => submit(selected)}>{action.button}</button>
      </div>}
      {view.submitted && <p role="status">Choice locked in. Waiting for the next step.</p>}
      {room.phase === 'discussion' && <p>Roundtable discussion</p>}
      {room.winner && <h2>{room.winner} win</h2>}
      <p>To reconnect, scan the host QR code again.</p>
    </>}
    {error && <p role="alert">{error}</p>}
    {connection && <button onClick={() => selectToken('')}>Back to join</button>}
  </main>
}
createRoot(document.getElementById('root')).render(<Controller />)
