# Google Play: listing and forms

What the Play Console asks for, ready to paste. The graphics beside this file
come from `tool/store.cjs`; the App Bundle comes from CI (each version's GitHub
release has `lords-of-llewsac-X.Y.Z.aab`).

## App details

- **Package name:** com.creationix.lol
- **App name** (30 characters at most): Lords of Llewsac, the same in the App
  Store, with the subtitle "Turn-based family strategy" there. The icon's name
  is Llewsac.
  Don't mention the 1986 game that inspired it, or its maker, in a listing.
- **App or game:** Game. **Free or paid:** Paid, $0.99, with no in-app purchases
  (Tim's decision, 18 Dec 2026, like Monkey Fist). The web game stays free: the
  store apps are a way to support it. Paid can't become free-then-paid again.
- **Category:** Strategy. **Tags:** Strategy, Board, Turn-based, Multiplayer.
- **Website:** https://lol.creationix.com/
- **Email** (shown on the listing): tim@creationix.com
- **Privacy policy:** https://lol.creationix.com/privacy.md

## Short description (80 characters at most)

Claim a coast, strike a deal, or take a rival's city. For 2 to 7 lords.

## Full description

Lords of Llewsac is a turn-based strategy game for the whole family.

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
- No ads, no in-app purchases, no accounts. Nothing about your play is shared
  unless you say yes. Works offline.
- Every game is kept: pick up where you left off, or rename and delete old ones.

The same game is free to play in your browser at lol.creationix.com.
Buying the app supports it.

## Graphics

- **App icon:** `icon-512.png` (512 x 512).
- **Feature graphic:** `feature-graphic.jpg` (1024 x 500).
- **Phone, tablet and Android TV screenshots:** `screen-1.png` to `screen-6.png`
  (1920 x 1080): the title, an attack and its result, trading, building, and the
  harvest. They're the golden screenshots from `test/ui_test.dart`.
- **Android TV banner:** `tv-banner.jpg` (1280 x 720).

- **AI label:** the castle and harbor picture (`tv/assets/harbor.jpg`) was made
  with ChatGPT's image generator. When the Console asks about AI-generated
  assets, label the ones it's in: the feature graphic, the Android TV banner and
  `screen-1.png` (the title). The icon and the other screenshots are drawn by
  the game's own code.

## App content (Policy → App content)

- **Privacy policy:** the URL above.
- **Ads:** No, the app doesn't contain ads.
- **App access:** All functionality is available without special access.
- **Content rating** (the IARC questionnaire, submitted 24 December 2026):
  category Game. Violence: Yes, because it asks about even inferences of
  violence, and lords attack lands and catapults destroy pieces. Then: implied
  violence against humans, fantastical setting, not pixelated or childlike,
  unrealistic reactions, "Referred to" and "Implied but not seen", no blood, not
  a realistic or historical war, nobody defenseless hurt, no fierce sounds. No to
  everything else, including users interacting: Google says multiplayer with no
  way to communicate is a No, and a device's name is picked from a list. The
  result is Everyone 10+ in North America, PEGI 7 in Europe, 12 in Taiwan.
- **Target audience:** 9-12, 13-15, 16-17, and 18 and over. Google blocks the
  groups under 9 because of the 10+ rating. It includes children, so Google's
  Families policy applies: nothing typed is ever sent, there's no chat, and no id
  follows a person from one game to the next. Not in the Teacher Approved program
  for now.
- **Trader status:** Yes. Terms of Service: https://lol.creationix.com/terms.md
- **Data safety:** as https://revision.studio/usage/privacy.md says. "App
  activity: Other actions", collected, optional, not shared, for Analytics:
  finished games, only after a yes, and the answers and rating a player sends.
  The same type for App functionality, processed ephemerally: an online game's
  moves pass through the game server. Encrypted in transit; Families commitment
  yes; deletion question No. Leave out "Other user-generated content".
- **Government apps, financial features, health:** No.

## Android TV

Under Test and release → Advanced settings → Form factors, add Android TV. It
needs the banner and at least one TV screenshot (the screenshots above work),
and Google reviews TV apps separately: the app is landscape, works with the
D-pad, and declares `android.software.leanback` as optional.
