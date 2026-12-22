# Google Play: listing and forms

What the Play Console asks for, ready to paste. The graphics beside this file
come from `tool/store.cjs`; the App Bundle comes from CI (each version's GitHub
release has `conquest-X.Y.Z.aab`).

## App details

- **Package name:** com.creationix.conquest
- **App name** (30 characters at most): Conquest
- **App or game:** Game. **Free or paid:** Paid, $0.99, with no in-app purchases
  (Tim's decision, 18 Dec 2026, like Monkey Fist). The web game stays free: the
  store apps are a way to support it. Paid can't become free-then-paid again.
- **Category:** Strategy. **Tags:** Strategy, Board, Turn-based, Multiplayer.
- **Website:** https://conquest.creationix.com/
- **Email** (shown on the listing): tim@creationix.com
- **Privacy policy:** https://conquest.creationix.com/privacy.md

## Short description (80 characters at most)

Claim a coast, strike a deal, or take a rival's city. For 2 to 7 lords.

## Full description

Conquest is a turn-based strategy game for the whole family.

Up to seven lords share a map of lands and coasts. Each year they harvest gold,
iron, coal, timber and horses, build cities and weapons, trade with each other,
and attack their neighbours' lands. Win the city race, or choose Domination and
be the last lord standing.

- Play against computer lords, or with friends and family on one screen: pass
  the phone, tablet or TV remote as the turn moves around the table.
- Play online: start a game and share its code, or find games on your home
  network.
- Four levels, from Beginner (gold, horses and cities) to Expert, with trade,
  ships across the sea and reinforcements.
- A new map every game, in three sizes, and the odds of every attack shown
  before you commit.
- Built for touch, mouse, keyboard and the Android TV remote.
- No ads, no in-app purchases, no accounts, no tracking. Works offline.
- Every game is kept: pick up where you left off, or rename and delete old ones.

The same game is free to play in your browser at conquest.creationix.com.
Buying the app supports it.

## Graphics

- **App icon:** `icon-512.png` (512 x 512).
- **Feature graphic:** `feature-graphic.jpg` (1024 x 500).
- **Phone, tablet and Android TV screenshots:** `screen-1.png` to `screen-6.png`
  (1920 x 1080): the title, an attack and its result, trading, building, and the
  harvest. They're the golden screenshots from `test/ui_test.dart`.
- **Android TV banner:** `tv-banner.jpg` (1280 x 720).

## App content (Policy → App content)

- **Privacy policy:** the URL above.
- **Ads:** No, the app doesn't contain ads.
- **App access:** All functionality is available without special access.
- **Content rating** (the IARC questionnaire): category Game. Violence: battles
  are shown only as lands changing colour and the odds of an attack, with no
  characters or injury; answer No unless the questionnaire counts abstract
  conquest. Users interacting: Yes, online games show the names players type to
  the other players in that game (there's no chat). No to everything else (fear,
  sexuality, language, controlled substances, crude humor, gambling, sharing
  location, digital purchases).
- **Target audience:** choosing any age under 13 puts the app under Google's
  Families policy, which has extra rules for online features. Check online play
  against it before choosing those ages; 13 and over is the simple choice.
- **Data safety:** nothing is shared with third parties, everything sent is
  encrypted in transit, and none of it is tied to a person or a device.
  - Online games send the game's moves and the player names typed in setup
    through the game server, processed ephemerally to pass them to the other
    players ("App activity: other actions" and "Other user-generated content",
    both optional and only for app functionality).
  - A store build sends a finished local game to Tim only after the player
    turns on "Share finished games" (off by default): its settings, each move
    with its timing and how it was made, who won and the app's version, under a
    random id made for that game. That is collected, optional data: "App
    activity: other actions", for analytics, not linked to the user.
  - Feedback the player writes and sends (a note and a rating) is "Other
    user-generated content", optional, for app functionality.
  - Otherwise local games send nothing.
- **Government apps, financial features, health:** No.

## Android TV

Under Test and release → Advanced settings → Form factors, add Android TV. It
needs the banner and at least one TV screenshot (the screenshots above work),
and Google reviews TV apps separately: the app is landscape, works with the
D-pad, and declares `android.software.leanback` as optional.
