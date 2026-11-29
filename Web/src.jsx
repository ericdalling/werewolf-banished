import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './style.css'

const key = 'banished-seat'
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
  const [view, setView] = useState(null)
  const [error, setError] = useState('')
  const [connection, setConnection] = useState('')
  const [busy, setBusy] = useState(false)
  const room = view?.room
  const name = id => id === 0 ? 'No preference' : room?.seats.find(seat => seat.id === id)?.name
  const selectToken = value => {
    if (value) localStorage.setItem(key, value)
    else localStorage.removeItem(key)
    setView(null)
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

  async function join(event) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    setBusy(true)
    try {
      const rejoin = String(form.get('rejoin')).trim()
      const result = rejoin
        ? await request('recover', { token: rejoin })
        : await request('join', { name: form.get('name'), roomCode: form.get('roomCode') })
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
      <label>Room code<input name="roomCode" defaultValue={new URLSearchParams(location.search).get('room') || ''} /></label>
      <label>Display name<input name="name" maxLength="40" /></label>
      <label>Private rejoin code<input name="rejoin" autoComplete="off" /></label>
      <button disabled={busy}>Join or rejoin</button>
    </form>
    {error && <p role="alert">{error}</p>}
  </main>

  const title = room?.phase === 'firstChoice' || room?.phase === 'finalChoice'
    ? choices[view.role] : phaseLabels[room?.phase]

  return <main>
    <h1>Werewolf: Banished</h1>
    {connection && <p role="status">{connection}</p>}
    {room?.paused ? <p>Game paused</p> : view && <>
      {room.phase === 'lobby' && <p>Waiting for the host</p>}
      {room.phase === 'reveal' && <>
        <h2>Your role is {view.role}</h2>
        {view.pack.length > 0 && <p>Packmates: {view.pack.map(name).join(', ')}</p>}
        {view.role === 'decoy' && <p>Once per game, your speaker suggestion directs the opening question.</p>}
        {view.canAct && <button disabled={busy} onClick={() => submit(null)}>Ready</button>}
      </>}
      {title && <h2>{title}</h2>}
      {room.phase === 'finalChoice' && Object.keys(view.firstPicks).length > 0 && <p>
        First picks: {Object.entries(view.firstPicks).map(([id, target]) => name(Number(id)) + ' → ' + name(target)).join(', ')}
      </p>}
      {title && !view.submitted && <div className="choices">
        {view.targets.map(id => <button key={id} disabled={!view.canAct || busy || !!connection} onClick={() => submit(id)}>{name(id)}</button>)}
      </div>}
      {view.submitted && <p role="status">Choice submitted</p>}
      {room.phase === 'discussion' && <p>Roundtable discussion</p>}
      {room.winner && <h2>{room.winner} win</h2>}
      <details><summary>Private rejoin code</summary><code>{token}</code></details>
    </>}
    {error && <p role="alert">{error}</p>}
    {connection && <button onClick={() => selectToken('')}>Back to join</button>}
  </main>
}
createRoot(document.getElementById('root')).render(<Controller />)
