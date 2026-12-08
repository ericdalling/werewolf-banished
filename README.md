# Werewolf: Banished

The Swift host owns room state, rules, deadlines, votes, and private role views. The browser controller is bundled in both Apple targets and served by the host over the local network. Connect the host and phones to the same LAN, open the native app, then scan its QR code. For manual join, open the LAN address shown on the host and enter the room code. If a phone disconnects, scan the same host QR in the original browser to resume its seat and any locked choice. The QR identifies the room; it does not grant access to someone else's seat. Keep the native host app open during a game. If the host process exits, start a new room.

Start with any player count from 4 to 20. Four players use Quick Play; five or more use Standard. Five-player Standard deals one Werewolf, one Protector, and three Loyalists.

## Host narration

Narration uses Apple's installed English voices. The host prefers a Premium voice, then Enhanced, and otherwise keeps the system default. Voice downloads and which voices Apple exposes vary by device. On iPad, check Settings → Accessibility → Read & Speak → Voices (or Spoken Content on older versions). No extra download is required to play; the app does not send narration text to a voice service.

## Development

Run `swift test` for the authoritative rules. Run `bash scripts/generate_controller.sh`, generate the branding catalogs as in Apple CI, and run `xcodegen generate` before building the iOS and tvOS targets. The JavaScript prototype under `mvp/` remains a historical reference and is outside the shipped controller.

See [the roadmap](https://github.com/users/ericdalling/projects/3) and [physical playtest checklist](https://github.com/ericdalling/werewolf-banished/issues/3).

The [storybook gameplay specification](docs/design/storybook-gameplay.md) and [UI storyboard](docs/design/Werewolf-Banished-UI-Storyboard.pdf) record the planned host and controller redesign.
