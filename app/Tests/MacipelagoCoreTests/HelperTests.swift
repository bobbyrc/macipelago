import Foundation
import Testing
@testable import MacipelagoCore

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
  var state = makeBase()
  apply(.available([10, 11, 99]), to: &state)
  #expect(state.available == [11])
  apply(.unavailable(reason: "failed"), to: &state)
  #expect(state.available.isEmpty)
  #expect(state.availability == .off("Couldn't work out what's available for this game."))
}
@Test func connectedKeepsSlotDataAndItemsKeepNetworkItem() {
  var state = SessionState()
  apply(.connected(team: 0, slot: 1, players: [], missing: [], checked: [], slotGames: [1: "G"],
                   slotData: .object(["goal": .int(0)])), to: &state, now: now)
  #expect(state.slotData == .object(["goal": .int(0)]))
  let item = NetworkItem(item: 5, location: 10, player: 1, flags: 1)
  apply(.receivedItems(index: 0, items: [item]), to: &state, now: now)
  #expect(state.items[0].network == item)
}

@Test func developmentConfigDropsInheritedPythonVariables() throws {
  setenv("PYTHONHOME", "/nonexistent", 1)
  defer { unsetenv("PYTHONHOME") }
  // nil when helper/.dev has not been set up on this machine
  guard let config = HelperConfig.development() else { return }
  #expect(config.environment["PYTHONHOME"] == nil)
  #expect(config.environment["SKIP_REQUIREMENTS_UPDATE"] == "1")
  #expect(config.environment["PYTHONPATH"] == config.workingDirectory.path)
}
