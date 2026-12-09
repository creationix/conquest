# Conquest's interface, from first principles

A proposal for one interaction model that works the same with a TV remote,
a touch screen and a mouse, worked through every decision in the game.

## 1. The three kinds of input

| | Remote (D-pad, OK, Back) | Touch | Mouse |
|---|---|---|---|
| Point at something | arrows move a cursor / focus | tap | hover (free) or click |
| Do it | OK | tap the action | click |
| Cheap preview | yes: moving costs nothing | **no**: every tap is a choice | yes: hovering |
| Precision on the map | one land per press, never misses | a fingertip covers small lands | exact |
| Reaching the panel | several presses away | one tap away | one click away |
| Back / undo | Back button | none built in (needs a visible Back) | Esc, or a visible Back |

What follows from the table:

- **Nothing can depend on hover.** Touch has none. A preview has to come
  from *selecting*, not from hovering, or the information has to be in the
  list already.
- **Selecting must never commit.** On touch, a tap that both selects and
  acts means a mis-tap loses a turn. On the remote, moving the cursor must
  stay free, because that's how you look around.
- **Committing must be cheap and obvious.** One extra tap or OK, always on
  the same kind of control: an action button that names its own result
  ("Attack Eberfell · 63%").
- **The map is the main surface,** and on the remote it's where the cursor
  lives. Every decision with a place in it should be made by pointing at the
  map, not by scrolling a list of land names. Most players don't know the
  land names.

## 2. The model: point at a land, then choose a verb

The pattern that falls out is **object, then verb**:

1. **Point at a land** (arrows, tap, or click). That land becomes *the
   selection*. Nothing happens to the game. The map marks it, and the panel
   shows a **land card**: owner, resource, city, weapon, horse, boats,
   defense, and what borders it.
2. **The panel lists what you can do with that land right now**, as action
   buttons. Each button states its full result, including odds. For example:
   - Development, your land: "Build a city · 4 gold · doubles 5 lands"
   - Conquest, an enemy land: "Attack with a horse from Harmore · 5 vs 3 · 63%"
   - Shipment, your land with a horse: "Move this horse…"
3. **Pointing at an action previews it on the map.** That means focusing it
   on the remote, hovering it with a mouse, or *tapping it once* on touch.
   The map draws every hop of the route and marks every land involved.
4. **Doing it:** OK on the remote, a click, or, on touch, a **second tap on
   the same action**. The action switches to a confirmed style ("Tap again
   to attack") after the first tap. A tap anywhere else just moves the
   selection.

Rules that hold everywhere:

- **Pointing at another land or the water always starts over.** Anything
  half-done is dropped silently: a chosen item, a planned attack still
  waiting on allies, a shipment source. Water clears the selection. No
  separate "call it off" step is needed, though a visible Back stays for
  touch.
- **One action per land per press.** No modes stacked on modes. The current
  "pick an item, then a place, then how to pay" becomes "point at a place;
  the panel offers each item you can afford there, one button per way to
  pay."
- **The panel never asks for information the map could show.** Sources,
  routes, defenses and stockpiles are drawn on the map. The panel holds
  verbs and numbers.
- **Sources and targets can't be confused.** In an attack, targets are
  enemy lands and sources are your own. So with a target selected, tapping
  one of *your* lands that can contribute selects that force instead of
  re-targeting. On touch, that replaces the hover preview entirely: tap the
  horse's land to bring the horse.

Layout: the map is on the left with the panel on the right (TV, Mac, tablet
landscape), or the map on top with the panel as a bottom sheet (phone
portrait). The panel always has three parts: **who and what** (one line),
**the land card plus actions** (scrolls), and the **turn controls** (End
turn / Skip / Back), always visible.

## 3. Every flow, simulated

Each flow lists the decision, the data needed to make it well, and what
each input does. "Now" is the current TV app.

### 3.1 Claiming lands (pick)

- **Decision:** which free land to claim.
- **Data:**
  - the land's resource;
  - how much it would produce;
  - how many of my lands it borders (defense);
  - whose lands it touches;
  - how many lands are left.
- **Now:** cursor on a free land, OK moves to "Claim X", then OK again.
  That's 2 presses after pointing.
- **Proposed:**
  - **Remote:** arrows move only between free lands, and the land card shows
    the data. OK claims. That's one press, which is safe because moving is
    free and the card is already up.
  - **Touch:** tap a land to show its card and "Claim Goldstead · gold",
    then tap the button.
  - **Mouse:** hover shows the card, click claims. The hover card makes
    this safe.
- **Map:** free lands lit. The selected land shows its neighbors faintly,
  with my lands marked, so "next to your own" is visible.

### 3.2 Placing the stockpile (year 1, or after losing it)

- **Decision:** which of my lands is safest.
- **Data:**
  - each land's defense;
  - how many enemy lands border it;
  - the strongest attack an enemy could bring against it.
- **Proposed:** every land of mine is marked with its defense on the map.
  The land card adds "safest of your lands" or "2 enemies border it". The
  action is "Keep the stockpile here", with the same press counts as 3.1.

### 3.3 Development (build)

- **Decision:** what to build, where, and how to pay.
- **Data:**
  - my stock;
  - each item's cost and the ways to pay;
  - for a city: which lands it doubles and how much more it yields;
  - for a weapon: the defense it adds here and next door;
  - for a boat: which waters it can launch on and which coasts it reaches;
  - cities so far, and how many are needed to win.
- **Now:** item first, then place, then a "Pay with" spinner, then confirm.
  That's 3 to 4 layers, and Back only peels one layer at a time.
- **Proposed:** place first.
  - Point at your land. The panel lists only what fits there:
    - "City · 4 gold · +6 a year"
    - "City · 1 gold, iron, coal, timber · +6 a year"
    - "Weapon · 2 gold · defense 4→7"
    - "Boat on North water · 3 timber"
  - Each way to pay is its own button, so the spinner goes.
  - Each water is its own boat button, drawn as a ghost boat on the map.
  - Pointing at a button previews it: doubled lands glow for a city, a ghost
    boat appears for a boat.
  - Lands where nothing fits aren't lit. **Done building** is always visible.
- Remote: point, then OK goes to the panel, then OK. Touch: tap the land,
  tap the button, tap again. Mouse: click the land, click the button.

### 3.4 Trading (3+ lords, Intermediate+)

- **Decision:** who to deal with, what to give and get, and whether to
  accept offers.
- **Data:**
  - my stock and theirs;
  - what each side could build after the trade ("then you can afford a
    city");
  - offers waiting on me.
- **Now:** stepper rows per good per side, which is long on the remote and
  fiddly on touch.
- **Proposed:**
  - Offers to me come first, each with Accept / Decline and "after this you
    could build: city".
  - To make an offer, pick a partner (their colored chip), then fill **two
    rows of goods** (give / get). Each good is a chip with − and + on touch,
    or left and right on the remote.
  - Common deals are one press: "Swap 1 iron for 1 coal", generated from
    what each side lacks for a city or weapon.
- Not map-based, so this is the one flow that's panel-only. That's fine.

### 3.5 Shipment (one move)

- **Decision:** what to move (stockpile, weapon, horse or boat), from
  where, to where.
- **Data:**
  - the defense of each place the stockpile could go;
  - legal destinations for the piece;
  - what a horse or boat would carry along.
- **Now:** a kind menu, then the source, then the destination, then confirm.
- **Proposed:** source first. Moving things is "take this, put it there".
  - Point at your land. The panel offers:
    - "Move the stockpile from here", if it's there;
    - "Move this horse";
    - "Move this weapon";
    - "Sail this boat".
  - Choosing one lights every legal destination. Pointing at a destination
    draws the hop(s), shows what rides along, and turns the button into
    "Move the horse to Lordale".
  - The stockpile is special: it can go to any of your lands. So when it's
    the only thing that can move (below Expert), the panel says "Point at
    where your stockpile should go" and lights your lands with their
    defense, as in 3.2. Nothing is pre-selected (your request).
  - **Skip** is always visible.

### 3.6 Conquest: attacking

- **Decision:** which land to attack, with what, and whether to go ahead
  once neighbors have chosen sides.
- **Data:**
  - for each target: my strength vs. theirs and the odds;
  - what I lose if it fails;
  - what I take if it works (stockpile, city);
  - for each force: the route (every hop: horse jump, weapon pickup, boat
    over water), its bonus, and what's at risk;
  - neighbors who could join, and the odds if they help either side.
- **Proposed:**
  1. **Choose a target.** Point at an enemy land. Every attackable land is
     lit, **with its best odds printed on it**, so the map is the
     comparison. The land card shows the defense breakdown (land, borders,
     horse, city, weapon, boats).
  2. **Choose a force.** The panel lists one button per force, each with
     its odds ("Horse from Harmore · +1 · 5 vs 3 · 63%"). Pointing at one
     draws its route as hops and outlines its lands. On touch, tapping one
     of your lands that holds that force selects it too.
  3. **Attack:** OK, a click, or a second tap on the selected force. With no
     neighbors involved, the battle starts at once.
  4. **Allies:** the plan stays on the map (route plus target) while each
     neighbor answers. A person at the TV gets the ally panel (3.7). When
     everyone has answered, the panel shows the final odds with **Attack
     now** / **Call it off**. Pointing at any other land calls it off and
     re-targets.
- **Move stockpile** (it uses an attack) lives here as an action on your
  own lands: point at one of your lands and choose "Move the stockpile here".
  No mode.

### 3.7 Conquest: choosing a side (a neighbor at the same TV)

- **Data:** who attacks whom, the current totals, my strength, and the
  result under each choice.
- **Now:** good. It has three buttons with the outcome on each.
- **Proposed:** keep it, and draw the attack's route on the map. A
  hand-off ("Blue, choose a side") comes first when someone else holds the
  remote.

### 3.8 Watching others (computer lords, network players)

- **Data:**
  - what they're about to do (target, route) before it happens;
  - the result;
  - a running list of what changed.
- **Now:** a preview on the map, toasts, and a banner.
- **Proposed:** keep it. The considered move uses the same route drawing as
  3.6, so it reads the same way. Controls: **pause and speed** (slow /
  normal / fast) in the menu, and the remote can look around the map
  meanwhile.

### 3.9 Passing the remote (hot seat)

- **Data:** whose turn it is, what phase, and everything that changed since
  my last turn, with places on the map.
- **Proposed:** the recap list (now per seat) **plus the same events drawn
  on the map behind the card**: lands that changed owner flash in the new
  owner's color, with an arrow from the attacker. Selecting a recap line
  points the map at it.

### 3.10 Menu, rules, game over

- These are panel-only lists, already fine on all three inputs.
- The rules follow the game's level (done).
- Touch needs a visible ☰ button, because there's no Back key. The remote
  keeps Back to open the menu.

## 4. What the map has to draw

The design pushes information onto the map, so the map needs a small,
consistent vocabulary:

| Mark | Meaning |
|---|---|
| Lit land with a white edge | you can choose it now |
| Pulsing gold outline | the selection |
| Red pulse | an attack target |
| Gold outline, no pulse | a land involved in the previewed action (source, stop on the way) |
| Arrow per hop, in the actor's color | a route: horse jump, weapon pickup, boat crossing |
| Small number on a land | odds (conquest) or defense (stockpile placement) |
| Ghost piece | where a new boat or a moved piece would go |
| Owner-color flash | changed since your last turn |

## 5. Press counts, before and after

Remote presses after the cursor is on the land (or after the choice, for
panels):

| Action | Now | Proposed |
|---|---|---|
| Claim a land | 2 | 1 |
| Place the stockpile | 2 | 1 |
| Build a city (two ways to pay) | item, OK, map, OK, spinner, OK: 5–6 | land, OK, pick the way to pay, OK: 3 |
| Attack, borders only | OK, OK: 2 | OK, OK: 2 |
| Attack with a horse | OK, down, OK: 3 | OK, down, OK: 3, with the route drawn |
| Move a horse (Expert) | menu, OK, map, OK, map, OK: 6 | land, OK, map, OK: 4 |
| Call off a waiting attack | focus the button, OK | point anywhere else |

On touch, every row is "tap the land, tap the action (and again to
confirm)" with no menus.

## 6. A suggested order of work

Each step stands alone and keeps the game playable:

1. **Map vocabulary:** routes as hops everywhere, odds and defense numbers
   on lands, the changed-lands flash. This is the foundation the others
   lean on.
2. **Conquest** as in 3.6, finishing what was started today: odds on the
   map, tap a source to choose a force, Move stockpile as a land action.
3. **Development** place-first, with one button per way to pay (3.3).
4. **Shipment** source-first (3.5).
5. **Claiming and stockpile placement** down to one press (3.1, 3.2).
6. **Trading** with goods chips and suggested swaps (3.4).
7. **Touch:** the two-tap confirm, a ☰ button, a visible Back, and the
   phone-portrait layout.

## 7. Three ways to play

The same screens serve all three; what changes is who a turn belongs to and
what the TV shows while it isn't yours.

- **Alone against the computer.** No hand-off card: the panel is always the
  one person's. Computer turns play on the map at the chosen speed (Slow,
  Normal, Fast in the menu); each considered move shows its route first.
- **Pass and play (hot seat).** Several people share one TV or tablet. Each
  turn starts with the hand-off card, which lists everything since that
  person's last turn and, behind it, outlines the lands that changed hands in
  the conqueror's color. A neighbor who must choose a side gets the panel
  without a hand-off, since everyone is in the room.
- **Several devices (network).** Each device shows its own lords' panels and
  watches the rest, as for computer lords. No hand-off card: a device knows
  whose turn is its own. The "since your last turn" list still applies,
  shown as a banner when a device's turn begins.

A game can mix them: two people on the TV, one on a phone, two computers.

### Network play, and cross-play with the web version

The web version already plays over revision: `/_revision/peer.js` for
signaling, WebRTC data channels, and one shared room state (`src/net/room.ts`)
in which the host applies every action. For the TV to join the same rooms it
needs, in Dart:

1. The room protocol: a port of `src/net/room.ts` (intents, seats, host
   succession), kept identical the way `lib/engine/` is, with a parity test.
2. Transport: WebRTC data channels (`flutter_webrtc`, which runs on Android
   TV and macOS) and revision's signaling, spoken directly over its WebSocket.
   The 15 KB message splitting matches the web version's.
3. Joining by room code, typed with the remote's arrows, or by scanning a QR
   code from a phone. The TV is best as a host: it stays on.

### Finding each other on the local network (mDNS)

Native apps can advertise and browse with mDNS (DNS-SD, e.g. service type
`_conquest._tcp`), so devices in the same house find each other with no code:

- A hosting TV or Mac advertises its room: code, host name, lords and free
  seats in the TXT record.
- Another native device lists those rooms under "Join a game nearby", one
  press to join.
- Between two native devices on the LAN, the connection can skip WebRTC and
  revision entirely: a plain WebSocket to the advertised port, carrying the
  same room messages. Works with no internet.
- Browsers can't do mDNS, so a web player still joins by code through
  revision. A native host that is advertised on the LAN also registers its
  code with revision, so both kinds of device can join the same game.

Order of work: the room protocol port and its parity test; LAN play between
native devices over mDNS and WebSockets (no internet needed, simplest to
test); then WebRTC and revision signaling for cross-play with browsers.
