# Client and tracker UI design

Status: draft for approval, 2026-12-09. Companion to `docs/design.md` (architecture). This doc
covers what the app looks like and how a player moves through it.

Decisions marked **(Bobby)** were made by Bobby in the design conversation. Decisions marked
**(my call)** are Claude's proposals that Bobby has not explicitly approved; correct them freely.

## Intent

Existing Archipelago trackers and clients on Windows are bland. This app should look like a
well-designed, beautiful piece of Mac software **(Bobby)**. Two things matter most **(Bobby)**:

1. It is easy to configure everything and get started.
2. Seeing the checks you have done and what you have left is simple and easy to parse at a glance.

## Goals, non-goals, anti-goals

Goals:

- A player goes from "my host sent me a file" to playing without seeing a settings screen.
- One look at the tracker answers "how far am I?" and "what can I do right now?".
- A compact mode sits beside the emulator during play **(Bobby)**.
- Light and dark appearances, both first-class **(Bobby)**.

Non-goals for this version: per-game map trackers, themes beyond Cartridge, iOS or iPadOS.
(Hosting a game was a non-goal until 2026-12-12; see `2026-12-12-host.md`.)

Anti-goals (it fails even if it works):

- It looks like a generic utility or a port of the Python/Kivy client.
- The player has to understand SNI, cores, bridges or ports to get going.
- The tracker claims a check is available when the app cannot actually know that.

## Approaches considered

Layout, shown as mockups:

- **A. Sidebar and list:** navigation left, expandable region list, activity feed right.
- **B. Dashboard:** summary strip and a grid of region cards.
- **C. Compact companion:** a slim window beside the emulator.

Chosen: **A as the main window, with C as a compact mode the player switches to (Bobby).** B was
not picked.

Visual style, shown on layout A: **Native** (system look), **Midnight** (dark-first, glowy) and
**Cartridge** (warm, playful, game-coloured). Chosen: **Cartridge, in light and dark (Bobby).**

Availability ("what can I reach now"): Archipelago's own rules through the bundled Python,
no availability in v1, or hand-written rules per game. Chosen: **Archipelago's own rules, with a
plain done/not-done fallback for games where that can't be exact (Bobby).** See "Availability".

## The Cartridge look

Reference: `mockups/cartridge-light-dark.jpeg` (and the `.html` source beside it).

![Cartridge light and dark](mockups/cartridge-light-dark.jpeg)

Character: paper tones, a deep coloured sidebar, round shapes, chunky progress bars, rounded
headings. Dark mode uses warm espresso browns and cream text, not cold grey, so both modes read
as the same app. The app follows the system appearance.

Tokens, as approved in the mockups:

| Token | Light | Dark |
|---|---|---|
| Window background | `#fbf7ef` | `#1f1b16` |
| Title bar | `#f3ecdf` | `#26211a` |
| Card / panel | `#ffffff` | `#2b261e` |
| Sidebar | `#1f3a34` | `#142b26` |
| Sidebar selection | `#2f5a50` | `#24493f` |
| Separator | `#e6dccb` | `#3b3429` |
| Text | `#2a2620` | `#f3ebdc` |
| Muted text | `#8c8475` | `#a39a88` |
| Accent (progress, available, done) | `#18a077` | `#3ecf9d` |
| Accent text on tint | `#0f7a5a` | `#63e0b4` |
| Hint | `#c0562f` | `#f0946a` |
| Progress track | `#e9dfcd` | `#3b3429` |

- Corner radius 12 pt for cards, nav rows and the status card; pills are fully round.
- Progress bars are 10 pt tall with round ends.
- Headings, region names and big numbers use SF Pro Rounded, bold. Body text is SF Pro Text, 13 pt.
- Pills: tinted background (accent at 16%) with accent text for "available"; muted for locked
  ("needs Cut"); hint colour for hinted checks.

Calls I made that the mockups don't settle **(my call)**:

- **Muted text contrast.** `#8c8475` on the light background is about 3.4:1, under the 4.5:1
  needed for small text. Darken it until it passes; keep the warm tone.
- **Game colour.** The sidebar takes a deep colour from the game being played (green for Emerald)
  from a small bundled table, with the green as the default. The accent stays the same green for
  every game, so "available" and "done" always look the same.
- **Never colour alone.** Done checks also get a filled circle and strikethrough; locked checks
  say why in words. VoiceOver labels on every row and control.
- **Game art.** The rounded tile next to the game name is a generated gradient with the game's
  colour, not box art (copyright).

## Main window (layout A)

Three columns:

1. **Sidebar** (about 196 pt): game tile, game name, "Playing as <slot>"; navigation rows
   Tracker (with done/total), Items (count), Hints (count), Chat (unread dot and count); at the
   bottom a status card: connection state and emulator ("RetroArch · mGBA").
2. **Content:** depends on the navigation row.
3. **Activity** (about 210 pt): newest first: "Received X from Y", "You sent X to Y", hints
   involving you. Relative times.

Title bar: room name, and a **Compact** button on the right.

### Tracker

- Header: "61 of 194 checks", an overall progress bar, and an "N available now" pill.
- Filter: **Available** (default) / **All** / **Done**.
- Region rows: disclosure arrow, region name, progress bar, done/total, and a pill: "N available",
  or the reason it's locked ("needs Cut").
- Expanded region: one row per check with a circle (empty or filled), the check name, and a pill:
  "available", the lock reason, or the hint ("hinted: Mara's Hookshot"). Done checks are struck
  through and sink to the bottom of the region.
- Regions with something available sort first; finished regions sort last and collapse
  **(my call)**.

### Items, Hints, Chat **(my call; not yet mocked)**

These follow the same visual language. Mock them and get Bobby's reaction before building.

- **Items:** everything received, grouped by kind (progression first), each with who sent it and
  when; a search field.
- **Hints:** two groups: hints for your items (where they are, whose world, found or not) and
  hints you hold for others. A hinted check also shows its pill in the Tracker.
- **Chat:** the room's messages with player names coloured consistently, a text field, and
  server commands (`!hint`) offered as buttons so players don't need to memorise them.

## Compact mode (layout C)

A slim window (about 310 pt wide) for use beside the emulator. Reference: right-hand windows in
the mockup above.

- Header band in the sidebar colour: progress ring with the percentage, "61 of 194", game and
  slot, connection state.
- "Available now · N": the regions with available checks, with counts, most first.
- "Latest": the two most recent activity items; an item that unlocks checks says so
  ("unlocks 9 checks").
- Bottom tabs: Tracker, Items, Hints, Chat.
- The title bar button reads **Full** and returns to the main window. Switching keeps the
  current section and remembers each mode's window position **(my call)**.
- Compact mode can float above other windows (a setting, off by default) **(my call)**.

## Getting started

Reference: `mockups/getting-started.jpeg`. Approved as shown **(Bobby)**.

![Getting started](mockups/getting-started.jpeg)

Principle: the player never sees settings unless something needs them.

1. **Home.** "Ready to play?" with one large drop zone: "Drop your patch file here". A small link
   offers "connect to a room" without a patch (PC games, chat and tracking only). Below, recent
   games with Resume. Opening a patch file from Finder does the same as dropping it.
2. **Checklist.** The app reads the game, player name and room from the patch file and lists only
   what this game needs: RetroArch found, the right core installed, the player's ROM (asked once,
   checked against the expected version, remembered). Each unmet row has one button that fixes
   it. **Play** enables when all rows are green.
3. **Launch.** Steps tick off: game patched, RetroArch opened, game linked, joining the room.
   A failed step says what went wrong in plain words and offers the fix in place. On success the
   tracker opens by itself.

Open points carried from the conversation:

- The room address is not always in the patch file. When it's missing, the checklist gains a
  "Room address" row with a text field.
- Installing a RetroArch core automatically is unverified. If it can't be done, that row's button
  opens RetroArch's core downloader with instructions.

## Availability

"Available" means: with the items received so far, Archipelago's own rules for this game say the
check can be reached. The server doesn't provide this; the app computes it.

How: reuse the community **Universal Tracker** (UT, `worlds/tracker` in
[FarisTheAncient/Archipelago](https://github.com/FarisTheAncient/Archipelago), MIT inherited from
Archipelago, v0.3.9 targets Archipelago 0.6.9). UT rebuilds the player's world locally with
Archipelago's generator, collects the received items into a state, and asks which locations are
reachable. Its logic core (`TrackerCore.py`) does not import the Kivy GUI, so it can run in the
bundled Python as a background helper that reports available location IDs and lock reasons to the
Swift app.

**Checked by running it (2026-12-10, throwaway spike, Pokémon Emerald only):** the core ran with no
GUI toolkit loaded, built the world in about 0.02 s and recomputed availability in 1–2 ms. It
needs a `Players` folder to exist and a `host.yaml` it can read; nothing else.

What UT needs differs per game, which gives three tiers the UI must handle:

| Tier | When | Official games today | What the player sees |
|---|---|---|---|
| Automatic | The game can rebuild from what the server sends, either on its own or through an adapter we write (below) | 7 on their own: Jak and Daxter, Mario Land 2, OSRS, Satisfactory, Timespinner, TUNIC, The Witness. By adapter: **Pokémon Emerald** | Availability, with no extra step |
| With your settings file | Games UT supports where we have no adapter yet | most games, until each gets an adapter | A gentle prompt: "Add your settings file to see what's available". This is the YAML the player wrote to join the game. Asked once per game, remembered |
| None | The game opts out of UT (Sonic Adventure 2 Battle, StarCraft II), the rebuild fails, or the player skips the settings file | | Plain done / not done. The Available filter and "available" pills are hidden; the header shows only "61 of 194 checks". A one-line note says why |

**Decision (user, 2026-12-10): automatic first.** A player should never have to find a file to
get availability for a game we launch with. For each such game we write a small adapter that
turns the settings the server already sends (its `slot_data`) back into a settings file, and
feed that to UT. The settings-file prompt stays only as an optional, explained fallback for
games without an adapter, and is never a required setup step.

Evidence for Emerald: the adapter is about ten lines (copy the options, map the Fly badge
requirement back to its option, pin the random free-fly city). On 4 generated games, 3 with
randomised settings, the rebuilt world had the same checks and the same reachable checks across
40 random item sets each; through UT's own core, 2 games × 20 item sets also matched. Not
covered: list-valued options (the server doesn't send them back, e.g. a custom free-fly
blacklist; they don't change which checks exist once the city is pinned, but this is reasoned,
not tested), a real hosted room, and any game other than Emerald. Every new adapter needs the
same comparison test before its game moves to the Automatic tier.

Rules for honesty (the anti-goal above):

- Never show an "available" pill the helper didn't produce.
- Some games randomise things UT can't see (entrances, random starts) unless the game shares
  them. UT documents these gaps. For affected games, label availability as approximate
  ("available, probably") rather than hiding it **(my call)**.
- If the helper is still rebuilding, show the done/not-done view with a small "working out what's
  available…" note; don't block the tracker.

The settings-file prompt lives on the tracker itself (a dismissible card above the region list)
for games without an adapter only. It is not a row in the getting-started checklist, and it
never blocks Play
**(my call)**.

"Lock reasons" ("needs Cut") are not something UT returns directly. First version: show
"not yet reachable" for locked checks, and add specific reasons only if the spike finds a cheap
way to derive them **(my call; the mockups show the ideal)**.

## Data and scope behind the screens

Answers to questions an independent reviewer raised. All **(my call)** unless marked.

- **Build order.** Nothing here exists yet except `bridge/`. The Swift protocol client
  (`docs/design.md` milestone 2) is part of this work. Build the done / not-done tracker first,
  against a fake data source and then the real client; availability is a layer added on top once
  the UT spike passes. The design must look complete without availability, because the "None"
  tier is permanent for some games.
- **Availability helper.** One long-lived helper process per game session: it rebuilds the world
  once, then recomputes on every received item and reports the full set of available location
  IDs each time. If the spike shows a rebuild takes more than a few seconds, the tracker shows
  done / not-done until it finishes.
- **Regions.** The server's name list has no regions. Group checks by the text before " - " in
  the location name when most of a game's names have it (Emerald: "Route 102 - Item"). Otherwise
  use the game's location groups from the server's DataPackage when it has them, and otherwise
  show one flat alphabetical list. No per-game region tables.
- **Games.** Design for any game; verify on Pokémon Emerald first, then one SNES game.
- **Patch files.** Read the game, player name and room address with Archipelago's own patch
  code in the bundled Python; don't re-implement the format in Swift. If the server asks for a
  password, prompt for it at the "Joining" step.
- **Settings file storage.** Copy the YAML into the app's own storage, per room and player.
- **One window.** Compact and Full are two layouts of the same window, not two windows; the
  window resizes and re-lays out, and each layout remembers its own position and size.
- **One game at a time.** One active game session in v1 (the emulator link uses fixed ports).
  Opening another game offers to end the current one.
- **Remembering games.** Store each room's last known state locally (counts, checked locations,
  received items), so Home can show "61 of 194" and Resume works before reconnecting.
- **Game colours.** A bundled table for the games the app can launch; everything else gets the
  default green.
- **"Approximate" games.** A hand-kept list, taken from UT's documented gaps, of games whose
  availability is labelled approximate.

## States the builder must cover **(my call)**

- **Disconnected / reconnecting:** status card turns amber and says so; the tracker stays
  readable with the last known state.
- **Emulator not linked:** status card says "Waiting for RetroArch" and offers "Open RetroArch".
- **No availability for this game:** see "Availability".
- **Empty:** nothing checked yet, nothing received yet; each list has a one-line friendly empty
  state, no blank panes.
- **Finished:** goal complete gets a celebratory header state; the tracker stays browsable.

## Left to the builder

- SwiftUI structure and component breakdown.
- Exact spacing, animation and window sizing beyond the mockups; keep the mockups' proportions.
- Icons (SF Symbols) for navigation rows and the Compact/Full button.
