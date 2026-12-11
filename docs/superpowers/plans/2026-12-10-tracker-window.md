# Tracker Window (done / not-done) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native Macipelago window that connects to an Archipelago room as a tracker and shows,
in the Cartridge look, which checks are done and which are left, plus a live activity feed.

**Architecture:** One Swift package in `app/` with two targets. `MacipelagoCore` holds everything
that is not pixels (protocol types, a pure state reducer, region grouping, the WebSocket client)
and is fully unit-tested. `Macipelago` is a thin SwiftUI executable that renders
`MacipelagoCore`'s state. The app is its own connection to the room (tag `Tracker`); it does not
talk to the emulator or to Python in this plan.

**Tech Stack:** Swift 6 (SwiftPM, no Xcode project), SwiftUI, Observation (`@Observable`),
`URLSessionWebSocketTask`, Swift Testing (`import Testing`). No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-09-client-tracker-ui-design.md` (look and behaviour),
`docs/design.md` (architecture). Protocol reference: Archipelago's `docs/network protocol.md`
at v0.6.9.

## Where this sits

The spec covers more than one plan. This is plan 1 of 5; each later plan gets its own document
when it starts.

1. **Tracker window, done / not-done (this plan).**
2. Availability: bundled Python helper running Universal Tracker, Emerald adapter, the
   Available filter and pills.
3. Getting started: Home, patch-file checklist, launch, remembered games.
4. Compact mode.
5. Items, Hints, Chat (mock first, per the spec).

So in this plan: no "available" pills, no Available filter, no compact button, and only the
Tracker row in the sidebar. This is exactly the spec's permanent "None" availability tier, so it
must look complete.

## Global Constraints

- macOS 14 or later; `swift-tools-version: 6.0`; builds and tests with `swift build` /
  `swift test` from `app/`; needs Xcode installed; build with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- No third-party packages.
- App name in all UI copy: `Macipelago`.
- Connect to the room with `tags: ["Tracker"]`, `game: ""`, `items_handling: 7`,
  `slot_data: true`, `version: {"major":0,"minor":6,"build":9,"class":"Version"}`. A tracker
  never sends `LocationChecks`.
- Colours come only from the spec's token table, through `Theme`. One exception decided here:
  light-mode muted text is `#6f6859` instead of `#8c8475` (5.17:1 on the window background,
  4.70:1 on the title bar; the spec asks for at least 4.5:1). Dark muted stays `#a39a88` (6.14:1).
- Corner radius 12 pt; progress bars 10 pt tall with round ends; headings, region names and big
  numbers in SF Pro Rounded bold (`.system(..., design: .rounded).bold()`); body 13 pt.
- Never colour alone: a done check has a filled circle and strikethrough; every row and control
  has an accessibility label.
- The app follows the system appearance; both light and dark are verified by screenshot.
- Commit after every task. Commit messages end with
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

Things the spec implies but does not spell out, most likely to bite first. Each has a test in the
task named.

1. **Location names with no " - " separator** (many games): the tracker must show one flat
   alphabetical list, not hundreds of one-check regions. Task 2.
2. **Unknown or new packet types and unknown fields** from a newer server: ignored, never a crash
   or a dropped connection. Task 1.
3. **Items re-sent after a reconnect** (`ReceivedItems` with `index: 0` replaces, a higher index
   appends, a gap asks for `Sync`): the item list must not double. Task 3.
4. **Wrong slot name or password**: the connect sheet shows the server's reason in plain words
   and stays open. Task 4 (client), Task 6 (copy).
5. **Connection drops mid-game**: last known state stays on screen, status says reconnecting,
   and the client retries. Task 3 (state), Task 4 (retry).

## File Structure

```
app/
  Package.swift
  Sources/MacipelagoCore/
    Packets.swift      wire types: decode server packets, encode client packets
    Regions.swift      Check, Region, grouping, filter and sort
    Session.swift      SessionState + the pure reducer apply(_:to:)
    APClient.swift     WebSocket transport, handshake, reconnect; owns an observable SessionStore
    SampleData.swift   a fixed Emerald-like state for --demo and tests
  Sources/Macipelago/
    MacipelagoApp.swift  entry point, window, --demo / --probe flags
    Theme.swift          colour tokens (light/dark), fonts, shared small views (ProgressBar, Pill)
    SidebarView.swift
    TrackerView.swift
    ActivityView.swift
    ConnectView.swift
  Tests/MacipelagoCoreTests/
    PacketsTests.swift  RegionsTests.swift  SessionTests.swift  APClientTests.swift
```

---

### Task 1: Package and wire types

**Files:**
- Create: `app/Package.swift`, `app/Sources/MacipelagoCore/Packets.swift`,
  `app/Sources/Macipelago/MacipelagoApp.swift` (placeholder that prints the app name so the
  executable target builds), `app/Tests/MacipelagoCoreTests/PacketsTests.swift`
- Modify: `.gitignore` (add `.build/`)

**Interfaces:**
- Produces:

```swift
public struct NetworkItem: Codable, Equatable, Sendable { public var item: Int; public var location: Int; public var player: Int; public var flags: Int }
public struct NetworkPlayer: Codable, Equatable, Sendable { public var team: Int; public var slot: Int; public var alias: String; public var name: String }
public struct MessagePart: Codable, Equatable, Sendable { public var type: String?; public var text: String; public var player: Int?; public var flags: Int? }
public struct GameData: Codable, Equatable, Sendable { public var item_name_to_id: [String: Int]; public var location_name_to_id: [String: Int] }

public enum ServerPacket: Equatable, Sendable {
  case roomInfo(seedName: String, passwordRequired: Bool, games: [String])
  case connected(team: Int, slot: Int, players: [NetworkPlayer], missing: [Int], checked: [Int], slotGames: [Int: String])  // slot_info[n].game
  case connectionRefused(errors: [String])
  case receivedItems(index: Int, items: [NetworkItem])
  case roomUpdate(checked: [Int]?)
  case printJSON(type: String?, data: [MessagePart], receiving: Int?, item: NetworkItem?)
  case dataPackage(games: [String: GameData])
  case unknown(cmd: String)
}
public func decodePackets(_ text: String) throws -> [ServerPacket]   // a frame is a JSON array of objects keyed by "cmd"

public enum ClientPacket: Equatable, Sendable {
  case getDataPackage(games: [String])
  case connect(name: String, password: String?, uuid: String)   // fills the fixed values from Global Constraints
  case sync
}
public func encodePackets(_ packets: [ClientPacket]) throws -> String
```

- [ ] **Step 1: Write `Package.swift`**: package `Macipelago`, `platforms: [.macOS(.v14)]`,
  targets `MacipelagoCore` (library target), `Macipelago` (executable, depends on Core),
  `MacipelagoCoreTests` (depends on Core).

- [ ] **Step 2: Write failing tests** in `PacketsTests.swift`:

```swift
@Test func decodesConnected() throws {
  let json = #"[{"cmd":"Connected","team":0,"slot":1,"players":[{"team":0,"slot":1,"alias":"Bridge","name":"Bridge"}],"missing_locations":[11,12],"checked_locations":[10],"slot_data":{"x":1},"slot_info":{"1":{"name":"Bridge","game":"Pokemon Emerald","type":1,"group_members":[]}},"hint_points":0}]"#
  #expect(try decodePackets(json) == [.connected(team: 0, slot: 1, players: [.init(team: 0, slot: 1, alias: "Bridge", name: "Bridge")], missing: [11, 12], checked: [10], slotGames: [1: "Pokemon Emerald"])])
}
@Test func decodesSeveralPacketsInOneFrame() throws {
  let json = #"[{"cmd":"ReceivedItems","index":0,"items":[{"item":5,"location":10,"player":1,"flags":1,"class":"NetworkItem"}]},{"cmd":"RoomUpdate","checked_locations":[11]}]"#
  #expect(try decodePackets(json) == [.receivedItems(index: 0, items: [.init(item: 5, location: 10, player: 1, flags: 1)]), .roomUpdate(checked: [11])])
}
@Test func unknownCommandAndExtraFieldsDoNotThrow() throws {
  #expect(try decodePackets(#"[{"cmd":"FromTheFuture","x":[1,{"y":2}]},{"cmd":"RoomUpdate","players":[],"brand_new":true}]"#) == [.unknown(cmd: "FromTheFuture"), .roomUpdate(checked: nil)])
}
@Test func decodesItemSendPrintJSON() throws {
  let json = #"[{"cmd":"PrintJSON","type":"ItemSend","receiving":1,"item":{"item":5,"location":10,"player":2,"flags":1},"data":[{"type":"player_id","text":"2"},{"text":" sent "}]}]"#
  #expect(try decodePackets(json) == [.printJSON(type: "ItemSend", data: [.init(type: "player_id", text: "2", player: nil, flags: nil), .init(type: nil, text: " sent ", player: nil, flags: nil)], receiving: 1, item: .init(item: 5, location: 10, player: 2, flags: 1))])
}
@Test func encodesConnectWithFixedTrackerValues() throws {
  let obj = try JSONSerialization.jsonObject(with: Data(encodePackets([.connect(name: "Bridge", password: nil, uuid: "u")]).utf8)) as! [[String: Any]]
  #expect(obj[0]["cmd"] as? String == "Connect")
  #expect(obj[0]["game"] as? String == "")
  #expect(obj[0]["tags"] as? [String] == ["Tracker"])
  #expect(obj[0]["items_handling"] as? Int == 7)
  #expect(obj[0]["slot_data"] as? Bool == true)
  #expect((obj[0]["version"] as? [String: Any])?["class"] as? String == "Version")
  #expect(obj[0]["password"] is NSNull || obj[0]["password"] == nil)
}
```

- [ ] **Step 3: Run** `cd app && swift test` — expected: compile failure, `decodePackets` not found.
- [ ] **Step 4: Implement `Packets.swift`.** Decode with a private `Decodable` envelope that
  reads `cmd` first and then the fields for that command; a malformed frame (not a JSON array)
  throws, an unrecognised `cmd` becomes `.unknown`.
- [ ] **Step 5: Run** `swift test` — expected: 5 tests pass. Run `swift build` — expected:
  `Build complete!`.
- [ ] **Step 6: Commit** `app/`, `.gitignore`: "Add Swift package and Archipelago wire types".

### Task 2: Checks, regions, filter and sort

**Files:**
- Create: `app/Sources/MacipelagoCore/Regions.swift`, `app/Tests/MacipelagoCoreTests/RegionsTests.swift`

**Interfaces:**
- Produces:

```swift
public struct Check: Identifiable, Equatable, Sendable { public var id: Int; public var name: String; public var done: Bool }   // name is the part after " - " when grouped
public struct Region: Identifiable, Equatable, Sendable {
  public var name: String; public var checks: [Check]      // not-done first, then done; each alphabetical
  public var id: String { name }; public var done: Int { get }; public var total: Int { get }; public var finished: Bool { get }
}
public enum TrackerFilter: String, CaseIterable, Sendable { case all = "All", left = "Left", done = "Done" }
/// names: location id -> full name. Grouped by the text before the first " - " when at least half the names contain it; otherwise one region named "All checks".
public func buildRegions(names: [Int: String], checked: Set<Int>) -> [Region]   // unfinished regions first (alphabetical), finished last
public func filter(_ regions: [Region], by: TrackerFilter) -> [Region]          // drops regions left empty by the filter
```

The spec's filter is Available / All / Done. Without availability the default is **Left** (not
done yet), which answers the same "what's left" question; plan 2 adds Available in front of it.
The spec's second fallback (location groups from the DataPackage) is dropped: the network
DataPackage carries only name-to-id maps, no groups.

- [ ] **Step 1: Write failing tests:**

```swift
let emerald = [1: "Route 102 - Item", 2: "Route 102 - Hidden Item", 3: "Petalburg City - Gym Leader", 4: "Champion"]
@Test func groupsByPrefix() {
  let r = buildRegions(names: emerald, checked: [])
  #expect(r.map(\.name) == ["Champion", "Petalburg City", "Route 102"])
  #expect(r[2].checks.map(\.name) == ["Hidden Item", "Item"])
}
@Test func nameWithoutSeparatorIsItsOwnRegionNamedForItself() { #expect(buildRegions(names: emerald, checked: [])[0].checks.map(\.name) == ["Champion"]) }
@Test func fewSeparatorsMeansOneFlatList() {
  let r = buildRegions(names: [1: "Boss Key", 2: "Ancient Chest", 3: "Cave - Pot"], checked: [])
  #expect(r.map(\.name) == ["All checks"])
  #expect(r[0].checks.map(\.name) == ["Ancient Chest", "Boss Key", "Cave - Pot"])
}
@Test func doneChecksSinkAndFinishedRegionsSortLast() {
  let r = buildRegions(names: emerald, checked: [1, 4])
  #expect(r.map(\.name) == ["Petalburg City", "Route 102", "Champion"])
  #expect(r[1].checks.map(\.done) == [false, true])
  #expect((r[1].done, r[1].total, r[2].finished) == (1, 2, true))
}
@Test func filters() {
  let r = buildRegions(names: emerald, checked: [1, 4])
  #expect(filter(r, by: .left).map(\.name) == ["Petalburg City", "Route 102"])
  #expect(filter(r, by: .done).flatMap(\.checks).map(\.id).sorted() == [1, 4])
  #expect(filter(r, by: .all) == r)
}
@Test func emptyInputGivesNoRegions() { #expect(buildRegions(names: [:], checked: []).isEmpty) }
```

- [ ] **Step 2: Run** `swift test --filter RegionsTests` — expected: compile failure.
- [ ] **Step 3: Implement `Regions.swift`.**
- [ ] **Step 4: Run** `swift test` — expected: all pass.
- [ ] **Step 5: Commit**: "Add region grouping, filter and sort".

### Task 3: Session state and reducer

**Files:**
- Create: `app/Sources/MacipelagoCore/Session.swift`, `app/Sources/MacipelagoCore/SampleData.swift`,
  `app/Tests/MacipelagoCoreTests/SessionTests.swift`

**Interfaces:**
- Consumes: `ServerPacket`, `NetworkItem`, `NetworkPlayer`, `GameData`, `buildRegions` (Tasks 1–2).
- Produces:

```swift
public enum ConnectionStatus: Equatable, Sendable { case idle, connecting, connected, reconnecting, refused(String) }
public struct ReceivedItem: Identifiable, Equatable, Sendable { public var id: Int /* position */; public var name: String; public var from: String; public var flags: Int }
public struct Activity: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable { case received, sent }
  public var id: Int; public var kind: Kind; public var item: String; public var otherPlayer: String; public var at: Date
}
public struct SessionState: Equatable, Sendable {
  public var status: ConnectionStatus = .idle
  public var room = ""            // seed name until the server gives something better
  public var game = ""; public var slotName = ""
  public var slot = 0; public var team = 0
  public var players: [Int: String] = [:]            // slot -> alias
  public var slotGames: [Int: String] = [:]
  public var data: [String: GameData] = [:]
  public var allLocations: Set<Int> = []; public var checked: Set<Int> = []
  public var items: [ReceivedItem] = []
  public var activity: [Activity] = []               // newest first, capped at 200
  public var needsSync = false                       // set when a ReceivedItems index leaves a gap
  public var regions: [Region] { get }               // buildRegions over this game's location names
  public var doneCount: Int { get }; public var totalCount: Int { get }; public var finished: Bool { get }
  public init()
}
public func apply(_ packet: ServerPacket, to state: inout SessionState, now: Date)
public func refusalMessage(_ errors: [String]) -> String
public enum SampleData { public static let emerald: SessionState }   // 194 checks, 61 done, 6 items, 5 activity entries, status .connected
```

Rules the reducer implements:

- `connected`: set slot, team, players, `slotGames`, `game = slotGames[slot]`, `slotName`,
  `checked`, `allLocations = missing ∪ checked`, status `.connected`.
- `roomUpdate(checked:)`: union into `checked`.
- `receivedItems(index: 0, …)` replaces `items`; `index == items.count` appends; any other index
  sets `needsSync = true` and changes nothing else. Item names resolve through the **receiving
  player's game** (`state.game`, since item IDs belong to the receiver's game), falling back to `"Item \(id)"`.
- `printJSON(type: "ItemSend")` with `receiving == slot` adds `.received`; with
  `item.player == slot` and `receiving != slot` adds `.sent`. Other types are ignored here.
- `connectionRefused`: status `.refused(refusalMessage(errors))`.
- `unknown`: no change.

`refusalMessage` copy, exact: `InvalidSlot` → "No player with that name is in this room.";
`InvalidPassword` → "That password isn't right."; `IncompatibleVersion` → "This room needs a
different Archipelago version."; `InvalidGame` → "That player is in a different game.";
anything else → "The room refused the connection (\(errors.joined(separator: ", ")))."

- [ ] **Step 1: Write failing tests** (build a small `base` state by applying a `dataPackage`
  for games "Pokemon Emerald" and "Other" and a `connected` for slot 1 of 2):

```swift
@Test func connectedFillsCountsAndGame() { /* expect game == "Pokemon Emerald", totalCount == 3, doneCount == 1, status == .connected, regions non-empty */ }
@Test func roomUpdateMarksChecksDone() { /* apply .roomUpdate(checked: [11]); expect doneCount == 2 */ }
@Test func itemsReplaceOnIndexZeroAndAppendOtherwise() {
  // apply index 0 with 2 items, then index 2 with 1 item -> 3 items; then index 0 with the same 3 again -> still 3
}
@Test func itemIndexGapRequestsSyncAndKeepsItems() { /* index 5 on 2 items -> items.count == 2, needsSync == true */ }
@Test func itemNameUsesSendersGame() { /* item id 5 means "Rare Candy" in Emerald and "Hookshot" in Other; item from player 2 -> "Hookshot" */ }
@Test func itemSendBecomesReceivedOrSentActivity() { /* receiving == 1 -> .received from "Mara"; player == 1, receiving == 2 -> .sent to "Mara"; neither -> no entry */ }
@Test func refusalIsPlainWords() { #expect(refusalMessage(["InvalidSlot"]) == "No player with that name is in this room.") }
@Test func finishedWhenEverythingChecked() { /* checked == allLocations -> finished == true; empty allLocations -> false */ }
@Test func sampleDataMatchesTheMockup() { #expect((SampleData.emerald.doneCount, SampleData.emerald.totalCount) == (61, 194)) }
```

Write each as real assertions with the values above; `now` is a fixed `Date(timeIntervalSince1970: 0)`.

- [ ] **Step 2: Run** `swift test --filter SessionTests` — expected: compile failure.
- [ ] **Step 3: Implement `Session.swift` and `SampleData.swift`.** `SampleData.emerald` is
  built by applying packets to an empty state, so it exercises the same reducer.
- [ ] **Step 4: Run** `swift test` — expected: all pass.
- [ ] **Step 5: Commit**: "Add session state reducer and sample data".

### Task 4: WebSocket client

**Files:**
- Create: `app/Sources/MacipelagoCore/APClient.swift`, `app/Tests/MacipelagoCoreTests/APClientTests.swift`

**Interfaces:**
- Consumes: `decodePackets`, `encodePackets`, `apply`, `SessionState`.
- Produces:

```swift
public protocol Transport: Sendable {            // one WebSocket connection
  func send(_ text: String) async throws
  func receive() async throws -> String          // throws when the socket closes
  func close()
}
@MainActor @Observable public final class SessionStore { public var state = SessionState(); public init() }
public func normalizeAddress(_ input: String) -> [URL]
// "archipelago.gg:38281" -> [wss://archipelago.gg:38281, ws://archipelago.gg:38281]; an explicit ws:// or wss:// is kept as the only entry;
// "localhost"/"127.0.0.1" with no scheme -> ws first; no port -> 38281; surrounding whitespace trimmed; empty -> []
@MainActor public final class APClient {
  public init(store: SessionStore, connectTransport: @escaping @Sendable (URL) async throws -> Transport = URLSessionTransport.connect)
  public func connect(address: String, slotName: String, password: String?) async   // returns when the session ends: refused, or disconnect() called
  public func disconnect()
}
public struct URLSessionTransport: Transport { public static func connect(_ url: URL) async throws -> Transport }
```

Handshake, in order: receive `RoomInfo` → send `GetDataPackage(games: roomInfo.games)` →
receive `DataPackage` → send `Connect` → receive `Connected` or `ConnectionRefused`. After that,
every frame is decoded and applied to `store.state`; when a packet leaves `needsSync` true, send
`Sync` and clear it. If the transport throws after `Connected`, set status `.reconnecting`, keep
all other state, and retry the whole handshake with delays of 1, 2, 4, 8, then 15 seconds
repeating. A refusal ends the session without retry. The delay function is an init parameter
(`sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }`) so
tests don't wait. `URLSessionWebSocketTask` needs `maximumMessageSize` raised (set 64 MiB):
a full DataPackage is larger than the 1 MiB default.

- [ ] **Step 1: Write failing tests** using a `FakeTransport` (an actor-backed script of frames
  to hand out and a record of frames sent):

```swift
@Test func normalizesAddresses() {
  #expect(normalizeAddress(" archipelago.gg:38281 ").map(\.absoluteString) == ["wss://archipelago.gg:38281", "ws://archipelago.gg:38281"])
  #expect(normalizeAddress("localhost").map(\.absoluteString) == ["ws://localhost:38281", "wss://localhost:38281"])
  #expect(normalizeAddress("ws://10.0.0.2:1234").map(\.absoluteString) == ["ws://10.0.0.2:1234"])
  #expect(normalizeAddress("").isEmpty)
}
@Test @MainActor func handshakeSendsPacketsInOrderAndFillsState() async { /* script RoomInfo, DataPackage, Connected, then close; expect sent cmds == ["GetDataPackage", "Connect"], store.state.totalCount == 3 */ }
@Test @MainActor func refusalSetsMessageAndDoesNotRetry() async { /* script RoomInfo, DataPackage, ConnectionRefused(InvalidSlot); expect status == .refused("No player with that name is in this room."), transports opened == 1 */ }
@Test @MainActor func dropAfterConnectedKeepsStateAndReconnects() async { /* first transport closes after Connected; second completes handshake and stays open until disconnect(); expect status went .reconnecting (record in the sleep hook), doneCount unchanged during the gap, transports opened == 2 */ }
@Test @MainActor func itemGapSendsSync() async { /* after Connected, script ReceivedItems index 5; expect a "Sync" frame sent */ }
@Test @MainActor func fallsBackToSecondURLWhenFirstFailsToOpen() async { /* connectTransport throws for wss://, succeeds for ws:// */ }
```

- [ ] **Step 2: Run** `swift test --filter APClientTests` — expected: compile failure.
- [ ] **Step 3: Implement `APClient.swift`.**
- [ ] **Step 4: Run** `swift test` — expected: all pass.
- [ ] **Step 5: Commit**: "Add Archipelago WebSocket client with reconnect".

### Task 5: Probe against a real server

Proves Tasks 1–4 against Archipelago itself before any UI exists.

**Files:**
- Modify: `app/Sources/Macipelago/MacipelagoApp.swift`

**Interfaces:**
- Consumes: `APClient`, `SessionStore`.
- Produces: `Macipelago --probe <address> <slot> [password]` prints one line,
  `<game> · <slot>: <done> of <total> checks, <n> items`, then exits 0; on refusal prints the
  refusal message to stderr and exits 1.

- [ ] **Step 1: Implement the flag** in the entry point (parse `CommandLine.arguments` before
  starting the SwiftUI app; wait for status `.connected` or `.refused`, 15 s timeout → exit 2).
- [ ] **Step 2: Start a real room.** Needs an Archipelago 0.6.9 checkout with a Python 3.13 venv
  and a generated Emerald seed (see `docs/design.md`, "Evidence", for how the bridge test did
  it). Run `python MultiServer.py --host 127.0.0.1 --port 38281 <seed>.archipelago`. Record the
  server's PID and stop it by PID when done.
- [ ] **Step 3: Run** `swift run Macipelago --probe 127.0.0.1:38281 Bridge` — expected:
  `Pokemon Emerald · Bridge: 0 of <total> checks, 0 items` with `<total>` equal to the location
  count the generator's spoiler log reports for that player.
- [ ] **Step 4: Run** `swift run Macipelago --probe 127.0.0.1:38281 Nobody` — expected: stderr
  `No player with that name is in this room.`, exit code 1.
- [ ] **Step 5:** In the server console run `/send Bridge Rare Candy`, re-run Step 3 — expected:
  `1 items`.
- [ ] **Step 6: Commit**: "Add --probe flag for checking the client against a real room".

### Task 6: Theme and the window

**Files:**
- Create: `app/Sources/Macipelago/Theme.swift`, `SidebarView.swift`, `TrackerView.swift`,
  `ActivityView.swift`, `ConnectView.swift`
- Modify: `app/Sources/Macipelago/MacipelagoApp.swift`

**Interfaces:**
- Consumes: `SessionStore`, `SessionState`, `Region`, `Check`, `TrackerFilter`, `filter`,
  `Activity`, `APClient`, `SampleData`.
- Produces: `Macipelago` opens the main window; `Macipelago --demo` opens it showing
  `SampleData.emerald` with no network.

Decisions:

- **Running without an app bundle.** `swift run` starts a bare executable; in `App.init` call
  `NSApplication.shared.setActivationPolicy(.regular)` and activate, or no window appears.
- **`Theme`**: one `static func color(_ token: Token, _ scheme: ColorScheme) -> Color` over an
  enum with the twelve tokens from the spec table (plus the muted-text override above), read via
  `@Environment(\.colorScheme)`. Shared views `ProgressBar(done:total:)` and `Pill(text:style:)`
  live here.
- **Window**: `WindowGroup` with `.windowStyle(.hiddenTitleBar)` and a custom 38 pt bar in the
  title-bar token showing the room name; minimum size 860 × 560. No Compact button (plan 4).
- **Sidebar** (196 pt, sidebar token; green is the only game colour in this plan): gradient
  game tile, game name, "Playing as <slot>", one nav row "Tracker" with `done/total`, and the
  status card at the bottom. Status card copy: `.connected` → "Connected"; `.connecting` →
  "Connecting…"; `.reconnecting` → "Reconnecting…" on an amber (`#d99a2b`) dot with the last
  state left on screen; `.idle` → "Not connected". No emulator line (plan 3).
- **Tracker**: header "\(done) of \(total) checks" in rounded bold with the overall
  `ProgressBar`; when `finished`, the header reads "All \(total) checks done!" with a
  `checkmark.seal.fill` symbol in the accent colour. Segmented filter Left (default) / All /
  Done. Region rows: disclosure arrow, name, `ProgressBar`, "done/total". Unfinished regions
  start expanded only if there are three or fewer regions; finished regions start collapsed.
  Check rows: `circle` or `checkmark.circle.fill`, name, strikethrough and muted when done. No
  pills (plan 2).
- **Empty states**, exact copy: no checks done and filter Done → "Nothing checked yet. Go find
  something!"; filter Left with everything done → "Nothing left. You found it all."; activity
  empty → "Items you send and receive will show up here."
- **Activity** (210 pt): "Received **X** from **Y**" / "You sent **X** to **Y**", newest first,
  relative times (`Text(date, style: .relative)`).
- **Connect** (shown instead of the three columns while status is `.idle`, `.connecting` or
  `.refused`): heading "Connect to a room", fields Room address (placeholder
  `archipelago.gg:38281`), Player name, Password (optional), a Connect button disabled until
  address and name are non-empty, a progress indicator while connecting, and the refusal message
  in the hint colour under the fields, with the form on a card in the panel token (the hint
  colour is 4.55:1 on the panel but only 4.26:1 on the window background). Last address and name are kept in `UserDefaults`
  (never the password). This is a stand-in for the Getting started flow in plan 3.
- **Accessibility**: each check row's label is "<name>, done" or "<name>, not done"; each region
  row "<name>, <done> of <total> done"; the progress bar is hidden from accessibility because
  the text beside it says the same thing.

- [ ] **Step 1: Implement `Theme.swift`** and replace the entry point with the window showing
  the three columns bound to a `SessionStore`; `--demo` preloads `SampleData.emerald`.
- [ ] **Step 2: Implement the four views.**
- [ ] **Step 3: Run** `swift build` — expected: `Build complete!` with no warnings from
  `Sources/`. Run `swift test` — expected: all pass.
- [ ] **Step 4: Look at it, light.** Run `swift run Macipelago --demo`, screenshot the window,
  and compare with `docs/superpowers/specs/mockups/cartridge-light-dark.jpeg` (left window).
  Check: paper background, deep green sidebar, 10 pt round bars, rounded bold headings, "61 of
  194 checks", done checks struck through and below not-done ones, no blank pane.
- [ ] **Step 5: Look at it, dark.** Switch the system appearance to dark (or run with
  `-AppleInterfaceStyle Dark`), screenshot, compare with the dark window in the same mockup:
  warm browns, cream text, no cold grey, no light-mode colour left behind.
- [ ] **Step 6: Live.** With the Task 5 server running, launch without flags, connect as
  `Bridge`, run `/send Bridge Rare Candy` in the server console — expected: an activity row
  appears without restarting. Connect as `Nobody` — expected: the refusal sentence under the
  fields, sheet still open. Stop the server by PID — expected: "Reconnecting…", tracker still
  readable; restart it — expected: "Connected" again and no duplicated items.
- [ ] **Step 7: Save the two screenshots** to `docs/superpowers/plans/evidence/tracker-light.png`
  and `tracker-dark.png`, and commit: "Add Cartridge tracker window".

---

## Not in this plan

Availability and pills, the Available filter, getting started (Home, patch files, launch,
remembered games, emulator status), compact mode, Items / Hints / Chat, per-game sidebar
colours, a signed `.app` bundle, and the independent review of `bridge/` that `docs/design.md`
asks for before the headless bundle.
