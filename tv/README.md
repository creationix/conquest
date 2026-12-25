# Lords of Llewsac for Flutter

This is the game for [the web](https://lol.creationix.com/app/),
Android TV, phones, tablets and macOS. Pass and play with 2 to 7 lords
or choose **Play online** from the game menu to share a room code.
From this directory, run `sh tool/web.sh` to rebuild `../site/app/`.

The [Encantis core](../encantis/README.md) handles map sampling, deal balancing and attack search. Run Dart tools with `dart run` to load the native library.

## Playing with the remote

- **Arrows** move a cursor over the map. The prompt on the right always talks
  about the land under the cursor: whether you can claim it, what it would
  cost to build there, your odds of conquering it.
- **OK** on the map jumps to the prompt's main button; **OK** again does it.
  Most moves are: point, OK, OK.
- **Right** from the map's edge (or **left** from the prompt) moves between
  them. Settings and amounts change with **left** and **right**.
- **Back** steps back (e.g. un-picks the boat you were moving), and on the map
  opens the menu: resume, how to play, hand a lord to the computer or take it
  back, quit. The game is saved after every move, so **Continue** on the title
  picks it up again.
- With two or more people, each turn starts with a "pass the remote" card and
  a recap of the battles since your last turn.
- Game controllers work too (A is OK, B is Back), and so do touch and a mouse.

## Sound

Every sound is synthesized by `tool/sounds.dart` (no recordings, nothing to
license): brass built from harmonics, harp plucks, drums, bells and metal at
their real overtone ratios, wind and sea from shaped noise, all in a stereo
hall. The big moments (an attack, a conquest, a lord falling, the victory
fanfare) carry a sub-bass layer at 30–55 Hz that a soundbar or subwoofer can
deliver; small TV speakers simply leave it out. Remote presses are tiny and
nearly bass-free.

The native builds use WAV. The web build uses AAC for smaller downloads. a MediaTek TV (a "Smart TV Pro", Android 14)
decodes AAC on its audio DSP, which piled up errors and cut out all of the
TV's sound. PCM goes around it.

Sound is Off / Soft / Full (Soft to start) and the wind and sea On / Off, in
the menu and on the setup screen. The cursor tick is rate-limited and varies
in pitch, the computer's moves are quieter than people's, and the background
dips under big moments.

## How it is built

| Path | What |
| --- | --- |
| `lib/engine/` | The rules, map generator, fair deal and computer lords, ported line by line from `../src/engine/`. Same seed, same map, same game: `test/parity_test.dart` replays seven all-computer games and checks every one ends exactly as the TypeScript engine's does. |
| `lib/ui/map_view.dart` | The map: a board image painted once per move, with the cursor, highlights and animations drawn over it each frame. |
| `lib/ui/game_screen.dart` | Every phase's prompt, laid out for a 1080p screen seen from the sofa, and the focus moves between map and prompt. |
| `lib/ui/setup_screen.dart` | Title and new-game screens, with a live map preview. |
| `lib/ui/sound.dart`, `tool/sounds.dart`, `assets/sounds/` | Playing sounds, and the synthesizer that makes them. |
| `lib/ui/session.dart`, `store.dart` | The local game host (computer lords pause so people can follow) and saving. |
| `android/` | Leanback launcher entry, TV banner, landscape. |

## Developing

```bash
flutter test                                   # engine parity + remote-driven UI tests
flutter test --update-goldens                  # also re-render test/screens/*.png
node tool/parity.ts > test/parity_expected.json  # after changing ../src/engine
flutter test tool/banner_test.dart                  # check the TV banner
flutter test tool/audit_test.dart --update-goldens   # every screen to build/audit/, to check by eye
dart run tool/sounds.dart                      # re-synthesize assets/sounds
flutter build apk --release
```

`test/screens/` holds screenshots of each screen at 1080p, rendered by the UI
tests while they drive the game with simulated remote keys.

## Packaging

Bump the version and build number in `pubspec.yaml`, then run
`node tool/brand.cjs` with Sharp available (0.35.5 on macOS). This renders
the app icons, Android adaptive layers and TV banner, launch images, and the
native title-screen version label. Rebuild the web game before publishing.
Keep the Android and Apple application IDs stable for in-place updates.
The Android signing configuration is for local devices only.

Tag the version commit with an annotated tag matching the pubspec version
(for example `v1.1.0`). Push the branch and tag together to Revision.
The browser title screen reads Revision's release metadata.
