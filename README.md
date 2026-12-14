# Conquest

[Website](https://conquest.creationix.com/) · [Play in your browser](https://conquest.creationix.com/app/)

Conquest is a turn-based strategy game for two to seven lords, inspired by
*Lords of Conquest* (Electronic Arts, 1986). Claim lands, trade resources,
build cities and defend them. By default, finish the year with at least
three cities and the sole lead to win. The last lord standing wins outright.

- **Solo or shared screen** — Choose Person or Computer for each seat.
- **Online** — Start a game, open the menu and choose **Play online**.
  Friends choose **Join a game** and enter the code. Flutter clients use
  Revision rooms over WebSocket. Old TypeScript WebRTC sessions cannot join.
- **Offline** — Open the game online first and let it cache. Local games
  save in this browser. Add the game to your home screen to open it directly.
- **Returning players** — On the same origin and browser profile, Flutter
  imports compatible local saves from the TypeScript client once. Imported
  games are kept as named saves. The original records are left in place.

## Development

Revision serves only `site/`. The homepage is plain HTML, CSS and JavaScript.
The [Flutter project](tv/README.md) in `tv/` is the game for web and native
platforms. Edit `tv/web/` and `tv/lib/`, then rebuild the generated `site/app/`.
Serve `site/` at the domain root so the game has the correct base URL.

```sh
(cd tv && flutter analyze && flutter test)
sh tv/tool/web.sh
```

The web build uses Flutter, rsync and macOS afconvert for changed audio.
Commit the generated app with its source. The homepage and game cache
independently. The game applies updates on the title screen.

`src/` contains the retired TypeScript version. Its engine remains a
reference for the parity tests. Run `npm ci` and `npm run check` to check
the reference code. Neither it nor the 2010 prototype in `legacy/` is public.

## Publishing

See AGENTS.md for the live preview. Push `master` to the `revision` remote
to deploy to conquest.creationix.com. Check the homepage, the game at
`/app/`, and offline reload before release.
