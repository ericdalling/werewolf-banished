# Werewolf: Banished

The Swift host owns room state, rules, deadlines, votes, and private role views. The browser controller is bundled in both Apple targets and served by the host over the local network. Connect the host and phones to the same LAN, open the native app, then scan its QR code. For manual join, open the LAN address shown on the host and enter the room code. A seat's private rejoin code is available on its controller. Keep the native host app open during a game. If the host process exits, start a new room.

Start with any player count from 4 to 20. Four players use Quick Play; five or more use Standard. Five-player Standard deals one Werewolf, one Protector, and three Loyalists.

## Development

Run `swift test` for the authoritative rules. Run `bash scripts/generate_controller.sh`, generate the branding catalogs as in Apple CI, and run `xcodegen generate` before building the iOS and tvOS targets. The JavaScript prototype under `mvp/` remains a historical reference and is outside the shipped controller.

See [the roadmap](https://github.com/users/ericdalling/projects/3) and [physical playtest checklist](https://github.com/ericdalling/werewolf-banished/issues/3).

The [storybook gameplay specification](docs/design/storybook-gameplay.md) and [UI storyboard](docs/design/Werewolf-Banished-UI-Storyboard.pdf) record the planned host and controller redesign.
