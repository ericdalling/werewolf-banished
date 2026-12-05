# Storybook gameplay and screen specification

The [UI storyboard](Werewolf-Banished-UI-Storyboard.pdf) shows the public Apple TV and iPad host alongside the private React controller. Pages 11–12 show all 20 public identities. This design builds on the player-driven flow in [#15](https://github.com/ericdalling/werewolf-banished/issues/15). Swift remains the authority for room state, seat eligibility and resolution.

## Join and introduce the village

| Screen | Shared host | Player controller |
| --- | --- | --- |
| Join and lobby | Show the room QR and code, joined player names, and Start game. Keep the join information visible throughout play. | Join by QR or room code, enter a name, and show waiting status. |
| Secret role | Ask everyone to check their phones. Show aggregate readiness without roles. | Show the same easy-to-recognize Loyalist or Werewolf illustration every game, with a text label, short objective and any private ability instructions. Wolves see their packmates. Packmates see the Decoy as a Werewolf. |
| Character reveal | After private Ready acknowledgments, advance through one public character card at a time. | Ready closes the secret card and advances to a shareable portrait and one short public first-person detail. Keep public profiles accessible during play. |
| Opening roundtable | Use a brief spoken invitation with matching display text and an explicit Continue action. Hold an open floor with no timer, forced speaker or ballot. | The Loyalist team sees private illustrated memories of the same opening event. Werewolves get a neutral prompt with no facts about the event. |

Deal each player a unique public identity independently of their secret role. Display the same public portrait and description on the host and phone. An adult can read either version aloud without exposing a secret role. Let players choose whether to introduce themselves, volunteer, ask another player a question or listen. Keep public profiles separate from private role views even when the shared screen displays a specific player's card.

### Priority 1 opening flow

The opening uses the approved storybook atlases and the 20 public character descriptions from pages 11–12. The private opening observations all describe a single event by the mill and creek after dusk. The brass key, flour tracks, and amber lantern illustrations connect observations by subject. Several characters can account for each subject.

As an interim handoff, **Continue** starts the two-tap night in both production Quick Play (four seats) and Standard (five to twenty). The legacy timed rules configuration still begins with its opening suspicion poll. The optional roundtable itself has no ballots, timer, or assigned speaker. The mode-specific first binding phase remains open for a later decision. See [#6](https://github.com/ericdalling/werewolf-banished/issues/6), [#15](https://github.com/ericdalling/werewolf-banished/issues/15), and the physical gate [#3](https://github.com/ericdalling/werewolf-banished/issues/3).

## Night actions and pack coordination

| Seat | First tap | Second tap |
| --- | --- | --- |
| Werewolf | Pick an eligible attack target. | Lock In. |
| Ordinary Loyalist | Pick another living player to invite to open at dawn. | Lock In. |
| Protector | Pick an eligible player to shield. | Lock In. |

- Keep the roster order, portrait rows, interaction rhythm and confirmation consistent. Let players revise a pending pick before locking. Keep any existing ability-eligibility restrictions. Give each active player a clear prompt that names their own action.
- Only living pack members can see provisional pack counts as teammates change their picks. Counts are available before any player has to lock in and show no voter identity. Keep pack counts off public and other private views. Resolve attack plurality from locked valid picks, select uniformly among tied leaders, and skip the attack when there are no valid picks.
- The host waits for all eligible lock-ins without a mandatory rapid countdown. Existing host controls handle pauses or disconnected players. Ineligible or eliminated seats never block advancement. Reject stale actions and conflicting retries, and resolve each phase once.
- Optionally offer **Look Closer** on the same part of the controller. The storyboard proposes queuing one additional illustrated clue for the Loyalist player once per match. It arrives at dawn and comes from the same event. On a wolf's phone the affordance expands the pack tally, which is already visible in compact form. The extra tap is optional and may be noticed by people sitting nearby. Keep its use out of public room state.

## Clues and the dawn roundtable

- At the opening and after each night, choose one event and distribute different, complementary illustrated observations to the Loyalist team. Pair each picture with concise text and an accessible description. With a fresh clue each round, a younger player should be able to retell something they saw from the image alone.
- Connect observations to public locations, props or habits that could fit several characters. For example, a brass key near the mill could implicate the Miller, while the Blacksmith also carries a similar key. Include genuine but misleading observations as red herrings. No clue identifies a secret role or verifies a player's account.
- Show the public outcome with matching spoken and written text. Send the affected controller an explicit wound or elimination notice as appropriate for the mode. Never expose the Protector or private targeting data in the public result.
- Use the Loyalists' private nominations to invite a first speaker before others have shared details. Phrase it as a question, allow the player to pass, and then open the floor. A player being asked first is a conversational lead, not proof. Open the floor directly when there is no clear nominee. Keep individual votes, nomination totals and private clues off the shared screen. This storyboard replaces the earlier public suspicion-tally prompt with the optional invitation.
- Let the host open the binding ballot when discussion is finished. Explain voting and its consequences on both screens. In Small Village, use the existing [#15](https://github.com/ericdalling/werewolf-banished/issues/15) rules for independent health and standing, first attack wounds and first conviction marks, and elimination on a second strike of the same kind. Keep the absolute-majority/no-conviction requirement and resolve applicable protection before applying a mark. Keep the established runoff and tally rules for modes that use them. A first mark has no allegiance reveal. Actual banishment reveals only allegiance. Give eliminated or banished players a clear spectator screen.

### Priority 2 compatibility and tuning

- Quick Play (four seats) and Standard (five to twenty) keep their current immediate elimination, private abstention, plurality ballot, one runoff, allegiance reveal, and victory rules. The separate Small Village ruleset is pending in [#15](https://github.com/ericdalling/werewolf-banished/issues/15), including wound visibility and balance. Both shipping modes use the same night and dawn flow. Five-player Standard deals one Werewolf, one Protector, and three Loyalists.
- A locked nomination from a surviving ordinary Loyalist or Holdout can invite any other surviving player. A tie or no preference opens the floor. The invitee can pass on their phone, and the host can open the floor when the player is finished.
- Look Closer gives each living Loyalist-aligned player one bonus observation per match. They queue it before locking in and receive it at dawn if they survive. Werewolves can expand their own aggregate pack display with the same button. Rematch resets the bonus. This uses the proposed once-per-match limit.
- Dawn uses a shuffled deck of four public-setting events. Each living Loyalist gets a distinct pair of illustrated facts from that event. The events rotate without repeats until the deck is exhausted. Clues describe events independently of the attack and sometimes point to ordinary village activity.
- The Decoy keeps their Werewolf attack and pack presentation in the two-tap flow. The old fourth-tap override remains in the legacy timed rules and is inactive in production while a replacement is decided in [#8](https://github.com/ericdalling/werewolf-banished/issues/8).

## Results and rejoin

At game end show the winner and all secret roles. Rematch keeps the connected seats, shuffles fresh roles and resets per-match abilities. Let a controller refresh or scan the persistent room QR again in its original browser to restore the same authenticated seat and any locked choice. Keep the QR and room code from granting access to another seat.

## Decisions to resolve before implementing affected paths

- Confirm how the opening roundtable hands off to the first binding phase in each mode. Retain existing mode-specific rules until the change is decided.
- Revisit the once-per-match bonus clue limit after the physical playtest.
- Redesign the Decoy's opening-speaker ability now that the fourth tap is removed. Document the revised ability before changing the expanded-role rules. Keep the existing Holdout eligibility and one-use rule.
- Decide whether to offer transfer to a different browser with private seat authentication. Same-browser QR rejoin is the normal UX.
- Confirm public visibility of Small Village wounds before implementing that UI state. The storyboard depicts a named public outcome, while #15 describes wounds as private. The affected phone must always receive its own notice.

## Acceptance checks

- Walk through all ten storyboard scenes on the actual Swift host and React controller. Verify the host is readable at TV distance and portrait phone layouts remain usable with long names and a large roster.
- Verify twenty unique public identities with independent role assignment. Check spectator, protected, locked and reconnecting screens as well as the primary path. Confirm a child can identify both team images and explain an illustrated clue without reading the caption.
- Verify no secret role, clue, target count, nomination or optional-clue usage leaks into public snapshots or another seat's view. Test revise-before-lock, pack changes, tied plurality, no valid picks, Shield, and never blocking on an eliminated seat.
- Verify voluntary introductions, the opening roundtable with no vote, invitation and pass, varied clue perspectives, genuine red herrings, ballots and mode-specific consequences. Cover QR rejoin and rematch. Track physical-device verification in [#3](https://github.com/ericdalling/werewolf-banished/issues/3).
