# Availability Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The tracker shows which checks the player can reach right now with the items they hold,
computed by Archipelago's own rules through Universal Tracker, and falls back honestly to plain
done / not done whenever it cannot know.

**Architecture:** A Python helper process (`helper/availability_helper.py`), one per game session,
runs Universal Tracker's `TrackerCore` (UT, the community tracker's logic core). The Swift app
starts it, sends it the session facts it already holds (game, slot, `slot_data`, location IDs) and
the full received-items list whenever that list grows, and reads back the full set of available
location IDs, one JSON object per line over stdin/stdout. Per-game adapters turn the server's
`slot_data` back into a settings file for UT; plan 2 ships the Pokémon Emerald adapter only.
Everything Swift-side that is not pixels or process plumbing stays in `MacipelagoCore` as pure,
tested code.

**Tech Stack:** Swift 6 (SwiftPM), SwiftUI, Swift Testing, `Foundation.Process`; Python 3.13,
Archipelago 0.6.9 (commit `e460ba5`), Universal Tracker tag `Tracker_v0.3.9` from
FarisTheAncient/Archipelago, `unittest`, `uv` for the virtualenv.

**Spec:** `docs/superpowers/specs/2026-12-09-client-tracker-ui-design.md` ("Availability", "Data
and scope behind the screens"), `docs/design.md` (architecture, decision 5 on the bundled Python),
evidence in `docs/superpowers/specs/spikes/`.

## Where this sits

Plan 2 of 5. Plan 1 (tracker window, done / not done) is on this branch. Later: 3 getting started,
4 compact mode, 5 Items / Hints / Chat.

## Decisions this plan makes

The three open questions, each with the recommendation this plan builds on:

1. **Where the helper gets Python during development: a developer-built environment now, bundling
   later.** `helper/setup-dev.sh` builds `helper/.dev/` (gitignored): Archipelago at `e460ba5`
   with `worlds/tracker` copied in from `Tracker_v0.3.9`, an empty `Players/`, a `host.yaml`, and
   a `uv` Python 3.13 venv with Archipelago's requirements minus Kivy, KivyMD, pyshortcuts and
   Pymem, plus `setuptools<81` (design decision 5). The app finds that folder from its own source
   location, so `swift run Macipelago` needs no configuration once the script has run. Why not
   bundle now: bundling means a relocatable universal2 CPython, an app bundle, and signing; plan 3
   (patching and launching) needs the same bundle and is the natural home for it; doing it here
   would roughly double this plan without changing a single line of the helper. The same script
   rebuilds the live-check setup that was lost. The app treats "no helper found" exactly like any
   other failure (done / not done plus a note), so the shipped app degrades the same way.
2. **Message format: newline-delimited JSON over the helper's stdin and stdout.** One JSON object
   per line in each direction; stderr is the helper's log and is passed through to the app's
   stderr. The helper points Python's `sys.stdout` at stderr before importing Archipelago, so
   stray `print` calls in worlds or UT (UT prints "found cached multiworld!") cannot corrupt the
   channel. Requests are idempotent: `items` always carries the whole list, so a lost or reordered
   update never leaves the helper with a partial picture. No sockets, no ports (design decision 6
   is satisfied trivially).
3. **How the helper learns items and `slot_data`: the app passes them in.** The Swift client
   already holds every fact the helper needs. A second connection would duplicate the handshake,
   password handling and reconnect logic in Python, and would pull in Archipelago's client stack.
   Passing facts in keeps the helper a plain function of its input: deterministic and testable
   from fixtures with no server.

Smaller calls made here **(my call)**, cheap to change:

- The helper is given the room's full location list (missing ∪ checked) as UT's "missing"
  set, so it reports every reachable location and never needs updates when checks are done; the
  app removes checked ones before display. Reachability only grows as items arrive, so the
  previous set stays truthful while a new one is computed: pills never flicker off and on.
- The Available filter replaces Left when availability is on (the spec lists only Available /
  All / Done); Left comes back whenever availability is off.
- Inside a region, not-done checks list available ones first, then the rest; done checks still
  sink to the bottom.
- The title bar shows the room address the player typed (e.g. `archipelago.gg:38281`). The
  protocol has no room name, and the seed number means nothing to a player.
- Only Emerald is automatic in this plan. The 7 games UT rebuilds without an adapter need their
  own comparison tests first (spec: "every new adapter needs the same comparison test").

## Global Constraints

- macOS 14 or later; `swift-tools-version: 6.0`; no third-party Swift packages.
- Build and test Swift with the Xcode toolchain: `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
  before `swift build` / `swift test` / `swift run` in `app/`. `xcode-select` on this Mac points
  at Command Line Tools, which lack SwiftUI's macro plugin. Verified 2026-12-10: with that
  variable and no `unsafeFlags`, `swift build` succeeds and `swift test` passes 3 runs out of 3;
  without it the build fails.
- Python pins: Python 3.13, Archipelago commit `e460ba5`, UT tag `Tracker_v0.3.9`,
  `setuptools<81`. Every Python process that imports Archipelago runs with
  `SKIP_REQUIREMENTS_UPDATE=1`, or it stops to ask about installing packages.
- Never show an "available" pill, count or filter the helper did not produce (spec). Availability
  is shown only from a helper `available` reply for the current session.
- Availability-off copy, exact (one line, muted, above the region list):
  - helper not found: "Can't show what's available: the availability helper isn't installed."
  - helper reports `no_adapter` or `unknown_game`: "Macipelago can't tell what's available in this game yet."
  - helper reports `opted_out`: "This game's authors ask trackers not to show what's available."
  - helper reports `failed`, exits, or cannot start: "Couldn't work out what's available for this game."
  - while the first reply is pending: "Working out what's available…"
- Pills use the existing `Pill(text:style: .accent)`; no new colours.
- Commit after every task. Commit messages end with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Do not merge pull request #1; push to `bobbyrc/mac-native-archipelago-client` only when asked.

## Wire format (app ↔ helper)

App → helper, one line each:

```json
{"cmd":"start","game":"Pokemon Emerald","slot":1,"slot_data":{...},"slot_name":"Bridge","team":0,"locations":[...ids]}
{"cmd":"items","items":[[item, location, player, flags], ...]}
```

Helper → app, one line per `items` request (or once, instead, when a session cannot be built):

```json
{"event":"available","locations":[...ids, sorted]}
{"event":"unavailable","reason":"no_adapter"|"unknown_game"|"opted_out"|"failed","detail":"<text for logs>"}
```

A `start` replaces any previous session in the same process. A malformed line is logged to stderr
and ignored. EOF on stdin ends the process with exit code 0.

## Review Focus

1. **Stray output on the helper's stdout** (a world or UT calling `print`): the protocol must stay
   clean and the app must ignore lines it cannot decode. Task 3 (every stdout line parses),
   Task 4 (undecodable line → `nil`).
2. **`slot_data` after a real JSON trip** (sets become lists, integers must stay integers, not
   `3.0`): the adapter must rebuild the same world from what actually crosses the wire. Task 3
   (comparison test round-trips through `json`), Task 4 (`JSONValue` keeps `3` an integer).
3. **The helper dies, hangs or the app quits**: pills disappear with the "Couldn't work out…"
   note; quitting the app never leaves a helper running. Task 3 (EOF exits), Task 6 (stream end
   → off), Task 7 (kill it live).
4. **A late reply from a previous session** (the player reconnects to another room while the old
   helper is still answering): it must not paint availability on the new session. Task 6.
5. **Old items replayed at connect or reconnect**: the first item list and a reconnect's full
   resend must not flood Activity, while a console-given item arriving later must appear once.
   Task 1.

## File Structure

```
helper/
  setup-dev.sh             builds helper/.dev (Archipelago + UT + venv + host.yaml); idempotent
  test.sh                  runs the Python tests inside helper/.dev
  adapters.py              ADAPTERS: game name -> slot_data-to-options function; Emerald
  availability_helper.py   Session (TrackerCore wrapper) + the stdin/stdout loop
  test_adapters.py         Emerald adapter unit tests
  test_availability.py     Emerald comparison test (the design's gate) + process tests
app/
  Package.swift                            drop unsafeFlags
  Sources/MacipelagoCore/
    Packets.swift          + JSONValue, slot_data on Connected
    Session.swift          + slotData, availability, available; room = address; console items
    Regions.swift          + available checks, Available filter, new sort
    Helper.swift           NEW: HelperRequest/HelperEvent wire types, Availability, notes, apply(event)
    AvailabilityService.swift  NEW: HelperChannel, HelperProcess, HelperConfig, AvailabilityService
    APClient.swift         calls the service; sets room
    SampleData.swift       + availability for --demo
  Sources/Macipelago/
    MacipelagoApp.swift    creates the service; --probe prints availability
    TrackerView.swift      filter set, pills, note line, empty state
  Tests/MacipelagoCoreTests/
    PacketsTests.swift  SessionTests.swift  RegionsTests.swift  APClientTests.swift
    HelperTests.swift  AvailabilityServiceTests.swift   (NEW)
.gitignore                 + helper/.dev/
```

---

### Task 1: Plan-1 leftovers: toolchain, title, console-given items

**Files:**
- Modify: `app/Package.swift`, `app/Sources/MacipelagoCore/Session.swift`,
  `app/Sources/MacipelagoCore/APClient.swift`, `app/Sources/MacipelagoCore/SampleData.swift`,
  `app/Tests/MacipelagoCoreTests/SessionTests.swift`, `app/Tests/MacipelagoCoreTests/APClientTests.swift`,
  `docs/superpowers/plans/2026-12-10-tracker-window.md`

**Interfaces:**
- Produces: `SessionState.room` holds the address passed to `APClient.connect` (trimmed); the
  `roomInfo` packet no longer changes it. `apply(.receivedItems…)` may append `.received` activity.

Rules:

- `.receivedItems`: remember `old = state.items.count` before applying. After the items are
  stored, for each newly stored item (position ≥ `old`) whose `location < 0` (given by the server
  console `/send`, sender slot 0, or by the `!getitem` cheat, sender = you), record `.received`
  with `otherPlayer = players[item.player] ?? "Server"` — but only if an item list has already
  been received in this state (a private `itemsLoaded` flag, set after the first
  `receivedItems`, never reset by the reducer). Items with `location >= 0` were found in a world
  and are already announced by `ItemSend`; never record them here.
- `.printJSON`: handle `ItemSend` only. Remove the `ItemCheat` branch: verified in
  `MultiServer.py` at `e460ba5`, console `/send` sends `NetworkItem(item, -1, 0)` plus a plain
  text broadcast with no type, and `!getitem` items also arrive through `ReceivedItems`, so the
  `ItemCheat` branch would double them.
- `SampleData.emerald` sets `room = "archipelago.gg:38281"` directly.

- [ ] **Step 1: Remove both `swiftSettings: [.unsafeFlags(...)]` blocks** from `Package.swift`.
  Run `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; cd app && swift build && swift test`
  three times — expected: `Build complete!` and all tests pass every time. If any run fails, put
  the flags back and record the failure in the task report instead.
- [ ] **Step 2: Write failing tests** in `SessionTests.swift`, replacing
  `hostGivenItemShowsAsReceivedFromServer`:

```swift
private let console = NetworkItem(item: 5, location: -1, player: 0, flags: 0)
private let found = NetworkItem(item: 5, location: 10, player: 2, flags: 0)
@Test func firstItemListIsNotActivity() {
  var state = makeBase()
  apply(.receivedItems(index: 0, items: [found, console]), to: &state, now: now)
  #expect(state.activity.isEmpty)
}
@Test func consoleItemAfterLoadIsReceivedFromServer() {
  var state = makeBase()
  apply(.receivedItems(index: 0, items: [found]), to: &state, now: now)
  apply(.receivedItems(index: 1, items: [console]), to: &state, now: now)
  #expect(state.activity.map(\.kind) == [.received])
  #expect((state.activity[0].item, state.activity[0].otherPlayer) == ("Rare Candy", "Server"))
}
@Test func reconnectResendAddsOnlyNewConsoleItems() {
  var state = makeBase()
  apply(.receivedItems(index: 0, items: [found]), to: &state, now: now)
  apply(.receivedItems(index: 1, items: [console]), to: &state, now: now)
  apply(.receivedItems(index: 0, items: [found, console, console]), to: &state, now: now)
  #expect(state.activity.count == 2)
  #expect(state.items.count == 3)
}
@Test func foundItemsComeOnlyFromItemSend() {
  var state = makeBase()
  apply(.receivedItems(index: 0, items: []), to: &state, now: now)
  apply(.receivedItems(index: 0, items: [found]), to: &state, now: now)
  #expect(state.activity.isEmpty)
}
@Test func itemCheatPrintJSONIsIgnored() {
  var state = makeBase()
  apply(.printJSON(type: "ItemCheat", data: [], receiving: 1, item: console), to: &state, now: now)
  #expect(state.activity.isEmpty)
}
@Test func roomInfoDoesNotRenameTheRoom() {
  var state = SessionState(); state.room = "localhost:38281"
  apply(.roomInfo(seedName: "12345", passwordRequired: false, games: []), to: &state, now: now)
  #expect(state.room == "localhost:38281")
}
```

  In `APClientTests.swift`, extend `handshakeSendsPacketsInOrderAndFillsState` to connect with
  address `" localhost:38281 "` and expect `store.state.room == "localhost:38281"`.
- [ ] **Step 3: Run** `swift test` — expected: the new tests fail.
- [ ] **Step 4: Implement** the rules above in `Session.swift`, set `store.state.room` right after
  the state reset in `APClient.connect`, and update `SampleData`.
- [ ] **Step 5: Run** `swift test` — expected: all pass.
- [ ] **Step 6: Correct plan 1's two known errors** in
  `docs/superpowers/plans/2026-12-10-tracker-window.md`: the Global Constraints line about
  "Command Line Tools only" becomes "needs Xcode installed; build with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`"; Task 3's "Item names resolve
  through the **sending player's game**" becomes the **receiving player's** game (what the code
  does, since item IDs belong to the receiver's game).
- [ ] **Step 7: Commit**: "Show console-given items, title by address, build without plugin flags".

### Task 2: Development environment and the Emerald adapter

**Files:**
- Create: `helper/setup-dev.sh`, `helper/test.sh`, `helper/adapters.py`, `helper/test_adapters.py`
- Modify: `.gitignore` (add `helper/.dev/`)

**Interfaces:**
- Produces:

```python
# helper/adapters.py
def emerald_options(slot_data: dict) -> dict: ...        # server slot_data (after JSON) -> the game's options section of a settings file
ADAPTERS: dict[str, Callable[[dict], dict]] = {"Pokemon Emerald": emerald_options}
```

- Produces: `helper/.dev/Archipelago` (cwd for every Python run; has `worlds/tracker`, empty
  `Players/`, `host.yaml`), `helper/.dev/venv/bin/python`; `helper/test.sh [unittest args]`.

`setup-dev.sh` (bash, `set -euo pipefail`, each step skipped when its result already exists):
partial clone of `https://github.com/ArchipelagoMW/Archipelago.git` into `.dev/Archipelago`
and check out `e460ba5`; shallow clone of `https://github.com/FarisTheAncient/Archipelago.git`
at tag `Tracker_v0.3.9` into a temp dir and copy its `worlds/tracker` in, then delete the temp
clone; `mkdir Players`; `uv venv --python 3.13 .dev/venv`; `uv pip install` the
requirements file with lines for `kivy`, `kivymd`, `pyshortcuts` and `Pymem` removed, plus
`setuptools<81`; create `host.yaml` by running
`python -c "import settings; settings.get_settings()"` from `.dev/Archipelago` with
`SKIP_REQUIREMENTS_UPDATE=1`. Ends by printing the two paths.

`test.sh`: `cd helper/.dev/Archipelago && SKIP_REQUIREMENTS_UPDATE=1 PYTHONPATH=<helper dir>:. ../venv/bin/python -m unittest discover -s <helper dir> -p 'test_*.py' "$@"`.

`emerald_options` is the spike's `slot_data_to_options`
(`docs/superpowers/specs/spikes/spike_adapter_lib.py`) carried over unchanged in behaviour: copy
every key except `free_fly_location_id`, `hm_requirements`, `world_version`; set
`hm_requirements` to `"fly_without_badge"` when `slot_data["hm_requirements"]["HM02 Fly"] == 0`,
else `"vanilla"`; when `free_fly_location` is truthy, set `free_fly_blacklist` to every city in
`BLACKLIST_OPTION_TO_VISITED_EVENT` except the one whose event maps to `free_fly_location_id`.
Import the Emerald constants inside the function, so importing `adapters` loads no world.

- [ ] **Step 1: Write `setup-dev.sh`, `test.sh`, `.gitignore`; run `helper/setup-dev.sh`** —
  expected: exits 0, `helper/.dev/Archipelago/worlds/tracker/TrackerCore.py`,
  `helper/.dev/Archipelago/host.yaml` and `helper/.dev/venv/bin/python` exist, and
  `helper/.dev/venv/bin/python --version` prints `Python 3.13.x`. Run it a second time —
  expected: exits 0 quickly, changes nothing.
- [ ] **Step 2: Write failing tests** in `test_adapters.py`:

```python
from worlds.pokemon_emerald.locations import VISITED_EVENT_NAME_TO_ID, BLACKLIST_OPTION_TO_VISITED_EVENT
from adapters import ADAPTERS, emerald_options

BASE = {"goal": 0, "free_fly_location": 0, "free_fly_location_id": 0, "world_version": "2.4.1",
        "remove_roadblocks": ["Route 110 Aqua Grunts"], "hm_requirements": {"HM02 Fly": ["Feather Badge"]}}

class EmeraldAdapter(unittest.TestCase):
    def test_registered(self): self.assertIs(ADAPTERS["Pokemon Emerald"], emerald_options)
    def test_copies_options_and_drops_server_only_keys(self):
        o = emerald_options(BASE)
        self.assertEqual(o["goal"], 0); self.assertEqual(o["remove_roadblocks"], ["Route 110 Aqua Grunts"])
        for k in ("free_fly_location_id", "world_version"): self.assertNotIn(k, o)
        self.assertEqual(o["hm_requirements"], "vanilla"); self.assertNotIn("free_fly_blacklist", o)
    def test_fly_without_badge(self):
        self.assertEqual(emerald_options({**BASE, "hm_requirements": {"HM02 Fly": 0}})["hm_requirements"], "fly_without_badge")
    def test_free_fly_city_is_pinned(self):
        fortree = VISITED_EVENT_NAME_TO_ID["EVENT_VISITED_FORTREE_CITY"]
        o = emerald_options({**BASE, "free_fly_location": 1, "free_fly_location_id": fortree})
        self.assertEqual(set(BLACKLIST_OPTION_TO_VISITED_EVENT) - set(o["free_fly_blacklist"]), {"Fortree City"})
```

- [ ] **Step 3: Run** `helper/test.sh -k EmeraldAdapter` — expected: fails, `adapters` not found.
- [ ] **Step 4: Implement `adapters.py`.**
- [ ] **Step 5: Run** `helper/test.sh -k EmeraldAdapter -v` — expected: 4 tests OK.
- [ ] **Step 6: Commit**: "Add helper dev environment script and Emerald settings adapter".

### Task 3: The helper process and the Emerald comparison test

**Files:**
- Create: `helper/availability_helper.py`, `helper/test_availability.py`

**Interfaces:**
- Consumes: `ADAPTERS` (Task 2).
- Produces:

```python
class Unavailable(Exception):
    def __init__(self, reason: str, detail: str = ""): ...   # reason: no_adapter | unknown_game | opted_out | failed
class Session:
    def __init__(self, game: str, slot: int, slot_name: str, team: int, slot_data: dict, locations: list[int]): ...  # builds the world; raises Unavailable
    def available(self, items: list[list[int]]) -> list[int]: ...   # sorted location IDs; raises Unavailable("failed") on any error
def serve(stdin: TextIO, out: TextIO) -> None: ...   # the loop; returns at EOF
# __main__: out = sys.stdout; sys.stdout = sys.stderr; then import Archipelago modules; serve(sys.stdin, out)
```

`Session.__init__`, in order: world class from `worlds.AutoWorld.AutoWorldRegister.world_types`
(missing → `unknown_game`); `disable_ut` set on it → `opted_out`; no entry in `ADAPTERS` →
`no_adapter`; write `{"name": slot_name, "game": game, game: adapter(slot_data)}` with
`yaml.safe_dump` into a fresh temp dir kept for the session's life; then, as the spike did,
`core = TrackerCore(logging.getLogger("ut"), False, False)`,
`core.set_slot_params(game, slot, slot_name, team)`, `core.player_folder_override = <dir>`,
`core.run_generator()`, `core.initalize_tracker_core(world_cls, slot_data)` (the misspelling is
UT's); `core.multiworld is None or core.player_id is None` → `failed` with the last line of
`core.gen_error`; finally `core.set_missing_locations(set(locations))`.
`available`: `core.set_items_received([NetworkItem(*i) for i in items])`,
`core.updateTracker()`, return `sorted(core.locations_available)`.

`serve` writes one JSON line per reply and flushes. `start` → build a `Session`; on
`Unavailable`, reply `unavailable` and drop any session. `items` with no session → no reply.
`items` raising `Unavailable` → reply it and drop the session. Unparseable line or unknown `cmd`
→ log to stderr, no reply.

The comparison test (the spec's gate for the Automatic tier) uses `Generate`/`Main` exactly as
`spike_adapter_lib.generate` does to make the "truth" world, and the spike's `reachable(mw,
item_names)` as the truth check. It goes through `Session`, the same code the process runs.

- [ ] **Step 1: Write failing tests** in `test_availability.py`:

```python
class EmeraldComparison(unittest.TestCase):
    def test_rebuilt_availability_matches_generation(self):
        # Seeds 100-103: seed 100 default options, 101-103 every scalar option "random" plus hm_requirements "random" (the spike's recipe).
        # For each: truth = generate(opts, seed); sd = json.loads(json.dumps(truth.worlds[1].fill_slot_data(), default=list))
        # locations = [l.address for l in truth.get_locations(1) if l.address is not None]
        # s = Session("Pokemon Emerald", 1, "P", 0, sd, locations)
        # self.assertEqual(set(s.core.multiworld ... locations with address), set(locations))
        # 20 random progression-item subsets (rng = random.Random(3)), as [[item_id, -1, 1, 1], ...]:
        #     self.assertEqual(set(s.available(items)), reachable(truth, names) & set(locations))
        ...

class HelperProcess(unittest.TestCase):   # runs availability_helper.py with sys.executable, cwd = AP dir, SKIP_REQUIREMENTS_UPDATE=1
    def test_start_then_items_replies_available_and_stdout_stays_clean(self):
        # send start (default-options Emerald seed, slot_name "P") + items [] + "not json\n" + items [[<Cut id>,-1,1,1],[<Stone Badge id>,-1,1,1]]; close stdin
        # every stdout line json-parses with an "event" key; exactly 2 lines; both "available";
        # set(first) <= set(second) <= set(locations); len(first) > 0; exit code 0 within 120 s
    def test_game_without_adapter(self):
        # start with game "Hollow Knight" -> one line {"event":"unavailable","reason":"no_adapter",...}
    def test_game_that_opts_out(self):
        # start with game "Sonic Adventure 2 Battle" (disable_ut = True at e460ba5) -> reason "opted_out"
    def test_unknown_game(self):
        # start with game "No Such Game" -> reason "unknown_game"
    def test_items_before_start_gets_no_reply_and_eof_exits(self):
        # send items only, close stdin -> no stdout, exit code 0
```

  Write every comment above as real code; generate the seed once per class in `setUpClass`.
- [ ] **Step 2: Run** `helper/test.sh -k EmeraldComparison -k HelperProcess` — expected: fails,
  `availability_helper` not found.
- [ ] **Step 3: Implement `availability_helper.py`.**
- [ ] **Step 4: Run** `helper/test.sh -v` — expected: all tests OK (adapter tests included).
  Record the comparison test's run time and the process test's time to first reply in the task
  report; the app's "Working out…" note covers that gap.
- [ ] **Step 5: Commit**: "Add availability helper with Emerald comparison test".

### Task 4: Swift wire types and availability state

**Files:**
- Create: `app/Sources/MacipelagoCore/Helper.swift`, `app/Tests/MacipelagoCoreTests/HelperTests.swift`,
  `app/Tests/MacipelagoCoreTests/TestSupport.swift` (`makeBase()` moved out of `SessionTests.swift`)
- Modify: `app/Sources/MacipelagoCore/Packets.swift`, `app/Sources/MacipelagoCore/Session.swift`,
  `app/Tests/MacipelagoCoreTests/PacketsTests.swift`, `app/Tests/MacipelagoCoreTests/SessionTests.swift`

**Interfaces:**
- Produces:

```swift
// Packets.swift
public enum JSONValue: Codable, Equatable, Sendable { case null, bool(Bool), int(Int), double(Double), string(String), array([JSONValue]), object([String: JSONValue]) }  // decodes Int before Double
// ServerPacket.connected gains a last associated value: slotData: JSONValue = .null   (from "slot_data"; absent -> .null)
// ReceivedItem: `flags: Int` is replaced by `network: NetworkItem` (the item as received)

// Helper.swift
public enum HelperRequest: Equatable, Sendable {
  case start(game: String, slot: Int, slotName: String, team: Int, slotData: JSONValue, locations: [Int])
  case items([NetworkItem])
}
public func encodeHelperRequest(_ request: HelperRequest) throws -> String   // one line, no trailing newline, keys sorted, the wire format above; locations sorted
public enum HelperEvent: Equatable, Sendable { case available(Set<Int>), unavailable(reason: String) }
public func decodeHelperEvent(_ line: String) -> HelperEvent?                // nil for anything that is not a known event
public enum Availability: Equatable, Sendable { case off(String), working, ready(Set<Int>) }   // off("") = nothing to say yet
public enum AvailabilityNote {
  public static let working: String; public static let missingHelper: String; public static let noAdapter: String
  public static let optedOut: String; public static let failed: String       // exact copy from Global Constraints
  public static func forReason(_ reason: String) -> String                    // no_adapter/unknown_game -> noAdapter; opted_out -> optedOut; else failed
}
public func apply(_ event: HelperEvent, to state: inout SessionState)        // available -> .ready; unavailable -> .off(forReason)

// Session.swift
// SessionState gains: slotData: JSONValue = .null (set on .connected), availability: Availability = .off("")
// and `available: Set<Int>` = the .ready set ∩ allLocations − checked; empty otherwise.
```

- [ ] **Step 1: Write failing tests:**

```swift
// PacketsTests.swift: update decodesConnected to expect slotData: .object(["x": .int(1)]) for "slot_data":{"x":1}
@Test func jsonValueKeepsIntegersAndNesting() throws {
  let v = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"a":3,"b":1.5,"c":[true,null,"s"],"d":{"HM02 Fly":0}}"#.utf8))
  #expect(v == .object(["a": .int(3), "b": .double(1.5), "c": .array([.bool(true), .null, .string("s")]), "d": .object(["HM02 Fly": .int(0)])]))
  #expect(String(decoding: try JSONEncoder().encode(JSONValue.int(3)), as: UTF8.self) == "3")
}
// HelperTests.swift
@Test func encodesStart() throws {
  #expect(try encodeHelperRequest(.start(game: "Pokemon Emerald", slot: 1, slotName: "Bridge", team: 0, slotData: .object(["goal": .int(0)]), locations: [12, 10]))
    == #"{"cmd":"start","game":"Pokemon Emerald","locations":[10,12],"slot":1,"slot_data":{"goal":0},"slot_name":"Bridge","team":0}"#)
}
@Test func encodesItemsAsTuples() throws {
  #expect(try encodeHelperRequest(.items([NetworkItem(item: 5, location: -1, player: 0, flags: 1)])) == #"{"cmd":"items","items":[[5,-1,0,1]]}"#)
}
@Test func decodesEvents() {
  #expect(decodeHelperEvent(#"{"event":"available","locations":[3,1]}"#) == .available([1, 3]))
  #expect(decodeHelperEvent(#"{"event":"unavailable","reason":"no_adapter","detail":"x"}"#) == .unavailable(reason: "no_adapter"))
  #expect(decodeHelperEvent("found cached multiworld!") == nil)
  #expect(decodeHelperEvent(#"{"event":"later"}"#) == nil)
}
@Test func notesForReasons() {
  #expect(AvailabilityNote.forReason("unknown_game") == "Macipelago can't tell what's available in this game yet.")
  #expect(AvailabilityNote.forReason("opted_out") == "This game's authors ask trackers not to show what's available.")
  #expect(AvailabilityNote.forReason("weird") == "Couldn't work out what's available for this game.")
}
@Test func availableExcludesCheckedAndUnknownLocations() {
  var state = makeBase()                         // checked [10], missing [11, 12]
  apply(.available([10, 11, 99]), to: &state)
  #expect(state.available == [11])
  apply(.unavailable(reason: "failed"), to: &state)
  #expect(state.available.isEmpty)
  #expect(state.availability == .off("Couldn't work out what's available for this game."))
}
@Test func connectedKeepsSlotDataAndItemsKeepNetworkItem() { /* .connected(..., slotData: .object(["goal": .int(0)])) -> state.slotData; a received item's .network equals what arrived */ }
```

- [ ] **Step 2: Run** `swift test` — expected: compile failures for the new names.
- [ ] **Step 3: Implement** `JSONValue` and `slot_data` decoding in `Packets.swift`, `Helper.swift`,
  and the `SessionState` additions. Encode requests by building a `JSONValue` and using
  `JSONEncoder` with `.sortedKeys`.
- [ ] **Step 4: Run** `swift test` — expected: all pass.
- [ ] **Step 5: Commit**: "Add helper wire types and availability state".

### Task 5: Available checks in regions, filter and sort

**Files:**
- Modify: `app/Sources/MacipelagoCore/Regions.swift`, `app/Sources/MacipelagoCore/Session.swift`
  (`regions` passes `available`), `app/Tests/MacipelagoCoreTests/RegionsTests.swift`

**Interfaces:**
- Consumes: `SessionState.available` (Task 4).
- Produces:

```swift
// Check gains `available: Bool` (true only when not done and in the available set); init gains `available: Bool = false`
// Region gains `var available: Int { get }`   (count of available checks)
public enum TrackerFilter: String, CaseIterable, Sendable { case available = "Available", all = "All", left = "Left", done = "Done" }
public func buildRegions(names: [Int: String], checked: Set<Int>, available: Set<Int> = []) -> [Region]
```

Sort, exact. Regions: those with `available > 0` first, then other unfinished, then finished;
inside each group alphabetical by `localizedStandardCompare`. Checks: not done before done;
among not done, available first; then alphabetical; then by `id`. Delete the region sort's last
line (`return a.name < b.name`): it runs only when the names are equal, and region names are
unique dictionary keys. Making it "live" is not possible either: `localizedStandardCompare`
already orders `"cave"` before `"Cave"` (checked 2026-12-10), and Swift's `==` treats
canonically equivalent strings as equal.
`filter(_, by: .available)` keeps checks that are available.

- [ ] **Step 1: Write failing tests:**

```swift
@Test func regionsWithSomethingAvailableSortFirst() {
  let r = buildRegions(names: emerald, checked: [], available: [1])     // emerald = the existing fixture
  #expect(r.map(\.name) == ["Route 102", "Other", "Petalburg City"])
  #expect(r[0].available == 1)
}
@Test func availableChecksListFirstAndDoneNeverAvailable() {
  let r = buildRegions(names: emerald, checked: [2], available: [1, 2])
  let route = r.first { $0.name == "Route 102" }!
  #expect(route.checks.map(\.id) == [1, 2])
  #expect(route.checks.map(\.available) == [true, false])
}
@Test func availableFilterKeepsOnlyAvailable() {
  let r = buildRegions(names: emerald, checked: [], available: [1, 3])
  #expect(filter(r, by: .available).flatMap(\.checks).map(\.id).sorted() == [1, 3])
}
```

- [ ] **Step 2: Run** `swift test --filter RegionsTests` — expected: compile failure.
- [ ] **Step 3: Implement**, and pass `available` from `SessionState.regions`.
- [ ] **Step 4: Run** `swift test` — expected: all pass, the existing Regions tests unchanged.
- [ ] **Step 5: Commit**: "Add available checks, Available filter and availability-first sort".

### Task 6: Running the helper from the app

**Files:**
- Create: `app/Sources/MacipelagoCore/AvailabilityService.swift`,
  `app/Tests/MacipelagoCoreTests/AvailabilityServiceTests.swift`
- Modify: `app/Sources/MacipelagoCore/APClient.swift`, `app/Sources/Macipelago/MacipelagoApp.swift`,
  `app/Tests/MacipelagoCoreTests/APClientTests.swift`

**Interfaces:**
- Consumes: `HelperRequest`, `encodeHelperRequest`, `decodeHelperEvent`, `apply(_: HelperEvent, to:)`,
  `AvailabilityNote`, `SessionStore` (Tasks 4, plan 1).
- Produces:

```swift
public protocol HelperChannel: Sendable {
  func send(_ line: String) throws                 // appends "\n"
  var lines: AsyncStream<String> { get }           // finishes when the process exits
  func stop()                                       // closes stdin, then terminates
}
public struct HelperConfig: Sendable {
  public var executable: URL; public var arguments: [String]; public var workingDirectory: URL; public var environment: [String: String]
  public static func development() -> HelperConfig?  // nil unless helper/.dev/venv/bin/python, helper/.dev/Archipelago and helper/availability_helper.py all exist
}
public final class HelperProcess: HelperChannel { public static func launch(_ config: HelperConfig) throws -> HelperChannel }
@MainActor public final class AvailabilityService {
  public init(store: SessionStore, launch: @escaping @MainActor () throws -> HelperChannel?)   // returns nil = helper not installed
  public func sessionChanged()   // call after every applied frame
  public func stop()             // stop the helper; availability -> .off("")
}
// APClient.init gains `availability: AvailabilityService? = nil`; connect() and disconnect() call stop();
// run() calls sessionChanged() after each frame's packets are applied.
```

`HelperConfig.development()` finds the repository from `#filePath` (four directories up from
`AvailabilityService.swift`); executable `helper/.dev/venv/bin/python`, arguments
`[<repo>/helper/availability_helper.py]`, working directory `helper/.dev/Archipelago`,
environment = the app's environment plus `SKIP_REQUIREMENTS_UPDATE=1` and
`PYTHONPATH=<helper/.dev/Archipelago>`. Mark it `// shortcut: finds the helper next to the source checkout, replace with the bundled Python in plan 3`.
`HelperProcess` leaves stderr inherited; it reads stdout with `fileHandleForReading.bytes.lines`.

`sessionChanged()` rules:

- Acts only when `status == .connected` and `game` is non-empty.
- Session key = (game, slot, team, slotName, slotData, allLocations). When it differs from the
  running helper's key: stop the old channel, set `.working`, call `launch()`; `nil` → `.off(missingHelper)`;
  throws → `.off(failed)`; otherwise send `start` then `items(state.items.map(\.network))`.
- Same key and `items.count` differs from the count last sent → send `items` with the full list.
- Each channel gets its own reader task. Events are applied only while that channel is the
  current one. When its stream finishes and it is still current (not stopped by us) →
  `.off(failed)`. A `send` that throws → `.off(failed)`, channel stopped.
- A reconnect to the same room produces the same key: the helper keeps running.

`MacipelagoApp` and `runProbe` create `AvailabilityService(store:launch: { try HelperConfig.development().map(HelperProcess.launch) })`
and pass it to `APClient`. `runProbe` waits after `.connected` until availability is `.ready` or
`.off` with a non-empty note (60 s budget, then prints anyway) and prints:
`<game> · <slot>: <done> of <total> checks, <n> items, <a> available` when ready, or
`… <n> items, availability off: <note>` otherwise.

- [ ] **Step 1: Write failing tests** with a `FakeChannel` (records sent lines; a continuation
  to push lines and finish the stream) and a launch closure that hands out fakes in order:

```swift
@Test @MainActor func startsHelperWithStartThenItems() { /* connected state; sessionChanged() -> sent cmds == ["start", "items"]; availability == .working */ }
@Test @MainActor func availableReplyBecomesReady() async { /* push {"event":"available","locations":[11]} -> eventually availability == .ready([11]) */ }
@Test @MainActor func newItemsSendFullListOnce() { /* append an item, sessionChanged() twice -> one more "items" line with 1 item */ }
@Test @MainActor func missingHelperShowsNote() { /* launch returns nil -> .off(AvailabilityNote.missingHelper) */ }
@Test @MainActor func helperExitTurnsAvailabilityOff() async { /* after .ready, finish the stream -> .off(AvailabilityNote.failed) */ }
@Test @MainActor func lateReplyFromOldSessionIsIgnored() async { /* change slotData -> second channel launched, first stopped; push "available" on the first -> availability stays .working */ }
@Test @MainActor func reconnectToSameRoomKeepsHelper() { /* sessionChanged() with an equal key again -> launches == 1 */ }
@Test func realProcessRoundTrip() async throws {
  // HelperProcess.launch(HelperConfig(executable: /bin/sh, arguments: [script], workingDirectory: tmp, environment: [:]))
  // script: `read l; echo '{"event":"available","locations":[3]}'; read l`
  // send a line -> first stream element decodes to .available([3]); stop() -> stream finishes
}
```

  In `APClientTests.swift`: `serviceSeesConnectedSession` — an `APClient` with a service and fake
  launcher completes the handshake; expect one launch and a `start` line containing
  `"game":"Pokemon Emerald"`.
- [ ] **Step 2: Run** `swift test` — expected: compile failure.
- [ ] **Step 3: Implement** `AvailabilityService.swift`, the `APClient` calls, and the app wiring.
- [ ] **Step 4: Run** `swift test` 3 times — expected: all pass every time (the reader tasks are
  the likeliest source of flakiness; a test that fails once is a bug, not noise).
- [ ] **Step 5: Commit**: "Run the availability helper from the app".

### Task 7: Tracker UI, demo data, live check

**Files:**
- Modify: `app/Sources/Macipelago/TrackerView.swift`, `app/Sources/Macipelago/MacipelagoApp.swift`
  (`RootView` passes availability to `TrackerView`), `app/Sources/MacipelagoCore/SampleData.swift`,
  `app/Tests/MacipelagoCoreTests/SessionTests.swift`
- Create: `docs/superpowers/plans/evidence/available-light.png`, `available-dark.png`,
  `available-live.png`

**Interfaces:**
- Consumes: `SessionState.availability`, `.available`, `Region.available`, `Check.available`,
  `TrackerFilter.available`, `AvailabilityNote`.
- Produces: `TrackerView(regions:done:total:availability:)` where `availability` is the state's
  `Availability`.

Decisions:

- **Filter options**: `.ready` → Available / All / Done, default Available; otherwise Left / All /
  Done, default Left. When the option set changes and the selection is not in the new set,
  select the new set's first option; All and Done survive the switch.
- **Header**: when `.ready`, a `Pill("\(n) available now", .accent)` after the progress bar,
  `n` = total available (shown even when 0).
- **Note line**: under the filter, 12 pt muted, for `.working` (`AvailabilityNote.working`, with
  a small `ProgressView`) and for `.off(note)` with a non-empty note (with `info.circle`).
  Nothing for `.ready` or `.off("")`.
- **Region row**: `Pill("\(n) available", .accent)` when `n > 0`. Accessibility label gains
  ", \(n) available" when `n > 0`.
- **Check row**: `Pill("available", .accent)` at the trailing edge when `check.available`.
  Accessibility label: "<name>, available" / "<name>, not done" / "<name>, done".
- **Expansion**: unchanged rule, plus regions with something available start expanded when
  three or fewer regions have something available.
- **Empty state** for Available, exact: "Nothing reachable right now. New items will open more up."
- **Demo**: `SampleData.emerald.availability = .ready(...)` with the IDs of the first 3 not-done
  checks of Route 102, Petalburg City, Rustboro City and Petalburg Woods and the first 2 of
  Route 104 (14 checks).

- [ ] **Step 1: Write the failing test** `@Test func sampleDataHasFourteenAvailable() { #expect(SampleData.emerald.available.count == 14) }`;
  run `swift test` — expected: fails. Implement `SampleData`; run — expected: passes.
- [ ] **Step 2: Implement the view changes.** Run `swift build` — expected: `Build complete!`
  with no warnings from `Sources/`; `swift test` — all pass.
- [ ] **Step 3: Look at it, light and dark.** `swift run Macipelago --demo --appearance light`,
  then `dark`; screenshot each. Check: "14 available now" pill, Available selected, regions with
  pills on top, "available" pills on not-done rows only, done rows struck through at the bottom,
  dark mode with no light-mode colour left behind. Save as `available-light.png` / `available-dark.png`.
- [ ] **Step 4: Start a real room.** Write `helper/.dev/seed/players/Bridge.yaml`
  (`name: Bridge`, `game: Pokemon Emerald`, `Pokemon Emerald: {}`); from `helper/.dev/Archipelago`
  run `SKIP_REQUIREMENTS_UPDATE=1 ../venv/bin/python Generate.py --player_files_path ../seed/players --outputpath ../seed`,
  then `SKIP_REQUIREMENTS_UPDATE=1 ../venv/bin/python MultiServer.py --host 127.0.0.1 --port 38281 ../seed/AP_<seed>.zip`
  in the background. Record its PID; stop it by PID at the end.
- [ ] **Step 5: Probe.** `swift run Macipelago --probe 127.0.0.1:38281 Bridge` — expected:
  `Pokemon Emerald · Bridge: 0 of <total> checks, 0 items, <a> available` with `0 < a < total`.
  In the server console: `/send Bridge Stone Badge` and `/send Bridge HM01 Cut`; probe again —
  expected: `2 items` and an available count greater than before. If it is not greater, stop and
  report; do not adjust the expectation.
- [ ] **Step 6: Window, live.** Pre-fill the connect form with
  `defaults write Macipelago lastAddress 127.0.0.1:38281` and `defaults write Macipelago lastSlot Bridge`
  (typing through Orca computer use does not register). Launch `swift run Macipelago`, connect —
  expected: title bar `127.0.0.1:38281`; "Working out what's available…" then pills and the
  Available filter. `/send Bridge Rare Candy` — expected: an Activity row "Received Rare Candy
  from Server". Find the helper's PID (`pgrep -f availability_helper.py`, only the one this run
  started) and kill it — expected: pills and the Available filter disappear, Left is selected,
  and the note reads "Couldn't work out what's available for this game." Screenshot the window
  before the kill as `available-live.png`. Afterwards `defaults delete Macipelago lastAddress`
  and `defaults delete Macipelago lastSlot`.
- [ ] **Step 7: Quit cleanly.** Quit the app — expected: `pgrep -f availability_helper.py`
  finds nothing within 5 s.
- [ ] **Step 8: Commit** the view, sample data and three screenshots: "Show availability in the tracker".

---

## Not in this plan

The settings-file prompt for games without an adapter; the 7 games UT rebuilds without a settings
file (each needs its own comparison test); lock reasons ("needs Cut"); the "approximate" label
and its hand-kept list; bundling Python and an app bundle (plan 3); compact mode; getting started;
Items, Hints and Chat; per-game sidebar colours; Activity's "unlocks 9 checks" line (compact mode).
