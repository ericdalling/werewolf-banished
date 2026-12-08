# Storybook gameplay and screen specification

The [UI storyboard](Werewolf-Banished-UI-Storyboard.pdf) shows the public Apple TV and iPad host alongside the private React controller. Pages 11–12 show all 20 public identities. This design builds on the player-driven flow in [#15](https://github.com/ericdalling/werewolf-banished/issues/15). Swift remains the authority for room state, seat eligibility and resolution.

## Current family playtest priorities

This section supersedes older storyboard details where they conflict. It describes the target, not what is already in the build. Offline narration and the approved portrait refresh are separate changes. The next gameplay order is:

1. [#27: Five-player Protector](https://github.com/ericdalling/werewolf-banished/issues/27). Verify nightly protection across two consecutive nights and after controller reconnect. Clearly separate the Protector role from the Loyalist team and from an ordinary Loyalist's dawn-speaker nomination.
2. [#26: Useful clues without a visible werewolf tell](https://github.com/ericdalling/werewolf-banished/issues/26). Make observations comparable, suspect-narrowing, private and visually consistent for every role, including Werewolves.
3. [#15: Small-table role variety](https://github.com/ericdalling/werewolf-banished/issues/15). Design and balance a small-table option before changing the deck. A one-use Seer and clue-based Tracker are proposals, not approved powers or shipped roles. Keep existing small and large game rules until the new deck and balance are decided.

[#28](https://github.com/ericdalling/werewolf-banished/issues/28) tracks the approved public art: twenty recognizable villagers, fewer smiles, worn details and a few overt red herrings. A suspicious glance, hidden lantern or second map is never proof of a secret role. Public identities stay independent of role assignment.

## Join and introduce the village

| Screen | Shared host | Player controller |
| --- | --- | --- |
| Join and lobby | Show the room QR and code, joined player names, and Start game. Keep the join information visible throughout play. | Join by QR or room code, enter a name, and show waiting status. |
| Secret role | Ask everyone to check their phones. Show aggregate readiness without roles. | Show the same easy-to-recognize Loyalist or Werewolf illustration every game, with a text label, short objective and any private ability instructions. Wolves see their packmates. Packmates see the Decoy as a Werewolf. |
| Character reveal | After private Ready acknowledgments, advance through one public character card at a time. | Ready closes the secret card and advances to a shareable portrait and one short public first-person detail. Keep public profiles accessible during play. |
| Opening roundtable | Use a brief spoken invitation with matching display text and an explicit Continue action. Hold an open floor with no timer, forced speaker or ballot. | Every living seat sees a private illustrated observation from the same opening event, including Werewolves and Decoy. The opening screen should not give away anyone's role by layout or how much they have to read. |

Deal each player a unique public identity independently of their secret role. Display the same public portrait and description on the host and phone. An adult can read either version aloud without exposing a secret role. Let players choose whether to introduce themselves, volunteer, ask another player a question or listen. Keep public profiles separate from private role views even when the shared screen displays a specific player's card.

### Priority 1 opening flow

The opening uses the approved storybook atlases and the 20 public character descriptions from pages 11–12. The private opening observations all describe a single event by the mill and creek after dusk. The brass key, flour tracks, and amber lantern illustrations connect observations by subject. Several characters can account for each subject.

As an interim handoff, **Continue** starts the two-tap night in both production Quick Play (four seats) and Standard (five to twenty). The legacy timed rules configuration still begins with its opening suspicion poll. The optional roundtable itself has no ballots, timer, or assigned speaker. The mode-specific first binding phase remains open for a later decision. See [#6](https://github.com/ericdalling/werewolf-banished/issues/6), [#15](https://github.com/ericdalling/werewolf-banished/issues/15), and the physical gate [#3](https://github.com/ericdalling/werewolf-banished/issues/3).

## Night actions and pack coordination

| Seat | First tap | Second tap |
| --- | --- | --- |
| Werewolf | Pick an eligible attack target. | Lock In. |
| Ordinary Loyalist | Pick another living player to invite to open at dawn. | Lock In. |
| Protector | Each night while alive, pick an eligible living player to shield (including yourself), or skip. The previous night's shield target is unavailable. | Lock In. |

- Keep the roster order, portrait rows, interaction rhythm and confirmation consistent. Let players revise a pending pick before locking. Keep any existing ability-eligibility restrictions. Give each active player a clear prompt that names their own action.
- Only living pack members can see provisional pack counts as teammates change their picks. Counts are available before any player has to lock in and show no voter identity. Keep pack counts off public and other private views. Resolve attack plurality from locked valid picks, select uniformly among tied leaders, and skip the attack when there are no valid picks.
- The host waits for all eligible lock-ins without a mandatory rapid countdown. Existing host controls handle pauses or disconnected players. Ineligible or eliminated seats never block advancement. Reject stale actions and conflicting retries, and resolve each phase once.
- Optionally offer **Look Closer** on the same part of the controller. The storyboard proposes queuing one additional illustrated clue for the Loyalist player once per match. It arrives at dawn and comes from the same event. On a wolf's phone the affordance expands the pack tally, which is already visible in compact form. The extra tap is optional and may be noticed by people sitting nearby. Keep its use out of public room state.

## Clues and the dawn roundtable

- At the opening and after each night, choose one shared event and give every living player a believable illustrated observation, including Werewolves and Decoy. Use the same title, reading volume, controls and feedback. Give players complementary perspectives they can compare; keep pack controls separate and private. Pair each picture with concise text and an accessible description.
- Ground observations in the dealt public characters and a consistent event. A first clue might identify the three villagers with access to the mill; a second observation of the east path might narrow that to two. No single observation identifies a role. Red herrings should have plausible innocent explanations and never contradict corroborated facts.
- Show the public outcome with matching spoken and written text. Send the affected controller an explicit wound or elimination notice as appropriate for the mode. Never expose the Protector or private targeting data in the public result.
- Use the Loyalists' private nominations to invite a first speaker before others have shared details. Phrase it as a question, allow the player to pass, and then open the floor. A player being asked first is a conversational lead, not proof. Open the floor directly when there is no clear nominee. Keep individual votes, nomination totals and private clues off the shared screen. This storyboard replaces the earlier public suspicion-tally prompt with the optional invitation.
- Let the host open the binding ballot when discussion is finished. Explain voting and its consequences on both screens. In Small Village, use the existing [#15](https://github.com/ericdalling/werewolf-banished/issues/15) rules for independent health and standing, first attack wounds and first conviction marks, and elimination on a second strike of the same kind. Keep the absolute-majority/no-conviction requirement and resolve applicable protection before applying a mark. Keep the established runoff and tally rules for modes that use them. A first mark has no allegiance reveal. Actual banishment reveals only allegiance. Give eliminated or banished players a clear spectator screen.

### Priority 2 compatibility and tuning

- Quick Play (four seats) and Standard (five to twenty) keep their current immediate elimination, private abstention, plurality ballot, one runoff, allegiance reveal, and victory rules. The separate Small Village ruleset is pending in [#15](https://github.com/ericdalling/werewolf-banished/issues/15), including wound visibility and balance. Both shipping modes use the same night and dawn flow. Five-player Standard deals one Werewolf, one Protector, and three Loyalists.
- A locked nomination from a surviving ordinary Loyalist or Holdout can invite any other surviving player. A tie or no preference opens the floor. The invitee can pass on their phone, and the host can open the floor when the player is finished.
- Look Closer gives each living Loyalist-aligned player one bonus observation per match. They queue it before locking in and receive it at dawn if they survive. Werewolves can expand their own aggregate pack display with the same button. Rematch resets the bonus. This uses the proposed once-per-match limit.
- Current implementation (superseded by #26): dawn rotates a shuffled deck of four events and delivers illustrated facts only to surviving Loyalists. Keep this description for compatibility; the target is the consistent all-seat design above.
- The Decoy keeps their Werewolf attack and pack presentation in the two-tap flow. The old fourth-tap override remains in the legacy timed rules and is inactive in production while a replacement is decided in [#8](https://github.com/ericdalling/werewolf-banished/issues/8).

## Results and rejoin

At game end show the winner and all secret roles. Rematch keeps the connected seats, shuffles fresh roles and resets per-match abilities. Let a controller refresh or scan the persistent room QR again in its original browser to restore the same authenticated seat and any locked choice. Keep the QR and room code from granting access to another seat.

## Decisions to resolve before implementing affected paths

- Confirm how the opening roundtable hands off to the first binding phase in each mode. Retain existing mode-specific rules until the change is decided.
- Revisit the once-per-match bonus clue limit and make any remaining optional action comparable on all phones. Verify identical clue presentation for Wolves and Loyalists; no blank screen or extra wait reveals a role.
- Redesign the Decoy's opening-speaker ability now that the fourth tap is removed. Document the revised ability before changing the expanded-role rules. Keep the existing Holdout eligibility and one-use rule.
- Decide whether to offer transfer to a different browser with private seat authentication. Same-browser QR rejoin is the normal UX.
- Confirm public visibility of Small Village wounds before implementing that UI state. The storyboard depicts a named public outcome, while #15 describes wounds as private. The affected phone must always receive its own notice.

## Acceptance checks

- Walk through all ten storyboard scenes on the actual Swift host and React controller. Verify the host is readable at TV distance and portrait phone layouts remain usable with long names and a large roster.
- Verify twenty unique public identities with independent role assignment. Check spectator, protected, locked and reconnecting screens as well as the primary path. Confirm a child can identify both team images and explain an illustrated clue without reading the caption.
- Verify no secret role, clue, target count, nomination or optional-clue usage leaks into public snapshots or another seat's view. Test revise-before-lock, pack changes, tied plurality, no valid picks, Shield, and never blocking on an eliminated seat.
- On 4/5/6 player fixtures, verify truthful clues can narrow a candidate group without a single-card role reveal, and that the same authenticated seat restores its private observation after reconnect. Verify a five-seat Protector sees the same role and shield action on consecutive nights and a regular Loyalist never sees that action.
- Verify voluntary introductions, the opening roundtable with no vote, invitation and pass, varied clue perspectives, genuine red herrings, ballots and mode-specific consequences. Cover QR rejoin and rematch. Track physical-device verification in [#3](https://github.com/ericdalling/werewolf-banished/issues/3).
