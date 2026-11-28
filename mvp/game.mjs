import { randomInt, randomUUID } from 'node:crypto'

export const supported = count => count === 4 || (count >= 6 && count <= 20)

export class Game {
  constructor() {
    this.players = []
    this.phase = 'lobby'
    this.revision = 0
    this.history = []
  }

  join(name) {
    if (this.phase !== 'lobby' || this.players.length >= 20) throw Error('Lobby is closed or full')
    if (typeof name !== 'string' || !name.trim() || name.length > 40) throw Error('Enter a name of up to 40 characters')
    const player = { id: this.players.length + 1, token: randomUUID(), name: name.trim() }
    this.players.push(player)
    return player.token
  }

  seat(token) {
    const player = token && this.players.find(player => player.token === token)
    if (!player) throw Error('Seat credential required')
    return player
  }

  get living() { return this.players.filter(player => player.alive) }

  transition(phase, seconds = 0) {
    this.phase = phase
    this.revision++
    this.inputs = new Map()
    this.deadline = seconds ? Date.now() + seconds * 1000 : null
  }

  start() {
    if (!['lobby', 'finished'].includes(this.phase) || !supported(this.players.length)) {
      throw Error('Start requires exactly 4 players or 6–20 players')
    }
    const count = this.players.length
    this.quick = count === 4
    const wolves = this.quick ? 1 : Math.floor(count / 4)
    const roles = Array.from({ length: count }, (_, index) =>
      index < wolves ? 'Werewolf' : !this.quick && index === wolves ? 'Protector' : 'Loyalist')
    for (let index = roles.length - 1; index > 0; index--) {
      const other = randomInt(index + 1)
      ;[roles[index], roles[other]] = [roles[other], roles[index]]
    }
    this.players.forEach((player, index) => Object.assign(player, { role: roles[index], alive: true }))
    this.history = []
    this.tally = []
    this.speaker = null
    this.runoff = []
    this.winner = null
    this.opening = true
    this.transition('reveal')
  }

  options(player, step) {
    const candidates = step === 1 || step === 2
      ? this.living.filter(target => player.role !== 'Werewolf' || target.role !== 'Werewolf')
      : this.living
    return this.phase === 'runoff' ? candidates.filter(target => this.runoff.includes(target.id)) : candidates
  }

  submit(token, revision, step, target) {
    const player = this.seat(token)
    if (revision !== this.revision || !player.alive || (this.deadline && Date.now() >= this.deadline)) {
      throw Error('This action is no longer available')
    }
    const values = this.inputs?.get(player.id) ?? []
    const steps = { reveal: 1, actions: 4, ballot: 1, runoff: 1 }[this.phase]
    if (!steps || !Number.isInteger(step) || step < 0 || step >= steps || step > values.length) throw Error('Invalid action step')
    if (step < values.length) {
      if (values[step] === target) return
      throw Error('This step was already submitted')
    }
    if (this.phase === 'reveal' && target !== null) throw Error('Invalid acknowledgement')
    if (target !== null && !this.options(player, this.phase === 'actions' ? step : 0).some(candidate => candidate.id === target)) {
      throw Error('Invalid target')
    }
    values.push(target)
    this.inputs.set(player.id, values)
  }

  count(votes) {
    const totals = new Map()
    for (const vote of votes) {
      if (vote != null) totals.set(vote, (totals.get(vote) ?? 0) + 1)
    }
    return [...totals].sort(([a, x], [b, y]) => y - x || a - b)
  }

  leaders(tally) {
    return tally.filter(([, count]) => count === tally[0]?.[1]).map(([id]) => id)
  }

  finishIfNeeded() {
    const wolves = this.living.filter(player => player.role === 'Werewolf').length
    this.winner = wolves === 0 ? 'Loyalists' : wolves * 2 >= this.living.length ? 'Werewolves' : null
    if (this.winner) this.transition('finished')
    return Boolean(this.winner)
  }

  eliminate(id, reason) {
    const target = this.living.find(player => player.id === id)
    if (!target) return
    target.alive = false
    this.history.push({ id, reason })
  }

  openActions() { this.transition('actions', 60) }

  resolveAttack() {
    const finalChoice = player => {
      const values = this.inputs.get(player.id)
      return values?.[2] ?? values?.[1]
    }
    const pack = this.living.filter(player => player.role === 'Werewolf')
    const leaders = this.leaders(this.count(pack.map(finalChoice)))
    const target = leaders.length === 1 ? leaders[0] : null
    const shielded = this.living.some(player => player.role === 'Protector' && finalChoice(player) === target)
    if (target && !shielded) this.eliminate(target, 'Night attack')
    else this.history.push({ reason: 'Nobody was eliminated overnight' })
    return Boolean(target && !shielded)
  }

  advance(revision, automatic = false) {
    if (revision !== this.revision) throw Error('Phase already advanced')
    switch (this.phase) {
      case 'reveal':
        if (this.inputs.size !== this.living.length) throw Error('Waiting for role acknowledgements')
        this.openActions()
        break
      case 'actions': {
        if (!automatic && Date.now() < this.deadline) throw Error('Private actions run for the full countdown')
        const submissions = [...this.inputs.values()]
        this.tally = this.count(submissions.map(values => values[0]))
        if (!(this.quick && this.opening)) {
          const killed = this.resolveAttack()
          if ((this.quick && killed) || this.finishIfNeeded()) {
            if (this.quick && killed) {
              this.winner = 'Werewolves'
              this.transition('finished')
            }
            break
          }
        } else {
          this.openingAttack = this.living.find(player => player.role === 'Werewolf')
          const picks = this.inputs.get(this.openingAttack.id)
          this.openingAttack = picks?.[2] ?? picks?.[1]
        }
        const preferred = this.count(submissions.map(values => values[3])).map(([id]) => id)
        this.speaker = [...preferred, ...this.tally.map(([id]) => id), ...this.living.map(player => player.id)]
          .find(id => this.living.some(player => player.id === id))
        this.transition('discussion')
        break
      }
      case 'discussion':
        if (this.quick && this.opening) {
          this.opening = false
          if (this.openingAttack) this.eliminate(this.openingAttack, 'Night attack')
        }
        this.transition('ballot', 45)
        break
      case 'ballot':
      case 'runoff': {
        if (!automatic && Date.now() < this.deadline && this.inputs.size !== this.living.length) {
          throw Error('Waiting for ballots')
        }
        const leaders = this.leaders(this.count([...this.inputs.values()].map(values => values[0])))
        if (leaders.length > 1 && this.phase === 'ballot') {
          this.runoff = leaders
          this.transition('runoff', 30)
          break
        }
        if (leaders.length === 1) this.eliminate(leaders[0], 'Banished')
        else this.history.push({ reason: 'Nobody was banished' })
        if (this.quick && this.living.some(player => player.role === 'Werewolf')) this.openActions()
        else if (!this.finishIfNeeded()) this.openActions()
        break
      }
      default: throw Error('Cannot advance this phase')
    }
  }

  view(token) {
    const player = token ? this.seat(token) : null
    const values = this.inputs?.get(player?.id) ?? []
    const step = values.length
    const privateActions = this.phase === 'actions'
    const canAct = Boolean(player?.alive && step < ({ reveal: 1, actions: 4, ballot: 1, runoff: 1 }[this.phase] ?? 0))
    const pack = player?.role === 'Werewolf' ? this.players.filter(seat => seat.role === 'Werewolf') : []
    return {
      phase: this.phase, revision: this.revision, deadline: this.deadline,
      roster: this.players.map(({ id, name, alive }) => ({ id, name, alive })),
      tally: this.tally, speaker: this.speaker, history: this.history, winner: this.winner,
      player: player && {
        id: player.id, role: player.role, canAct, step,
        targets: canAct && this.phase !== 'reveal'
          ? this.options(player, privateActions ? step : 0).map(({ id }) => id) : [],
        pack: this.phase === 'reveal' ? pack.map(({ id }) => id) : [],
        firstPicks: privateActions && step === 2
          ? pack.filter(seat => seat.alive).map(({ id }) => [id, this.inputs.get(id)?.[1] ?? null]) : []
      }
    }
  }
}
