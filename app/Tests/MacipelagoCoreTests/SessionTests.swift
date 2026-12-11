import Foundation
import Testing
@testable import MacipelagoCore

private let now = Date(timeIntervalSince1970: 0)

private func makeBase() -> SessionState {
  var state = SessionState()
  apply(.dataPackage(games: [
    "Pokemon Emerald": GameData(
      item_name_to_id: ["Rare Candy": 5],
      location_name_to_id: ["Route 102 - Item": 10, "Route 102 - Hidden Item": 11, "Petalburg City - Gym Leader": 12]),
    "Other": GameData(item_name_to_id: ["Hookshot": 5], location_name_to_id: ["Chest": 10]),
  ]), to: &state, now: now)
  apply(.connected(
    team: 0, slot: 1,
    players: [
      NetworkPlayer(team: 0, slot: 1, alias: "Bridge", name: "Bridge"),
      NetworkPlayer(team: 0, slot: 2, alias: "Mara", name: "Mara"),
    ],
    missing: [11, 12], checked: [10],
    slotGames: [1: "Pokemon Emerald", 2: "Other"]), to: &state, now: now)
  return state
}

@Test func connectedFillsCountsAndGame() {
  let state = makeBase()
  #expect(state.game == "Pokemon Emerald")
  #expect(state.slotName == "Bridge")
  #expect(state.status == .connected)
  #expect(state.totalCount == 3)
  #expect(state.doneCount == 1)
  #expect(state.regions.map(\.name) == ["Petalburg City", "Route 102"])
}

@Test func roomUpdateMarksChecksDone() {
  var state = makeBase()
  apply(.roomUpdate(checked: [11]), to: &state, now: now)
  #expect(state.doneCount == 2)
}

@Test func itemsReplaceOnIndexZeroAndAppendOtherwise() {
  var state = makeBase()
  let a = NetworkItem(item: 5, location: 10, player: 1, flags: 0)
  let b = NetworkItem(item: 5, location: 11, player: 2, flags: 1)
  let c = NetworkItem(item: 5, location: 12, player: 1, flags: 0)
  apply(.receivedItems(index: 0, items: [a, b]), to: &state, now: now)
  apply(.receivedItems(index: 2, items: [c]), to: &state, now: now)
  #expect(state.items.count == 3)
  apply(.receivedItems(index: 0, items: [a, b, c]), to: &state, now: now)
  #expect(state.items.count == 3)
  #expect(state.items.map(\.id) == [0, 1, 2])
  #expect(state.needsSync == false)
}

@Test func itemIndexGapRequestsSyncAndKeepsItems() {
  var state = makeBase()
  let a = NetworkItem(item: 5, location: 10, player: 1, flags: 0)
  apply(.receivedItems(index: 0, items: [a, a]), to: &state, now: now)
  apply(.receivedItems(index: 5, items: [a]), to: &state, now: now)
  #expect(state.items.count == 2)
  #expect(state.needsSync == true)
}

@Test func receivedItemNameUsesOwnGame() {
  var state = makeBase()
  apply(.receivedItems(index: 0, items: [
    NetworkItem(item: 5, location: 10, player: 2, flags: 1),
  ]), to: &state, now: now)
  #expect(state.items[0].name == "Rare Candy")
  #expect(state.items[0].from == "Mara")
}

@Test func itemSendBecomesReceivedOrSentActivity() {
  var state = makeBase()
  // Received: sent to slot 1 by Mara; the name comes from slot 1's game.
  apply(.printJSON(type: "ItemSend", data: [], receiving: 1,
                   item: NetworkItem(item: 5, location: 10, player: 2, flags: 0)), to: &state, now: now)
  #expect(state.activity.count == 1)
  #expect(state.activity[0].kind == .received)
  #expect(state.activity[0].otherPlayer == "Mara")
  #expect(state.activity[0].item == "Rare Candy")

  // Sent: slot 1 sends to Mara; the name comes from Mara's game.
  apply(.printJSON(type: "ItemSend", data: [], receiving: 2,
                   item: NetworkItem(item: 5, location: 11, player: 1, flags: 0)), to: &state, now: now)
  #expect(state.activity.count == 2)
  #expect(state.activity[0].kind == .sent)
  #expect(state.activity[0].otherPlayer == "Mara")
  #expect(state.activity[0].item == "Hookshot")

  // Neither sender nor receiver is slot 1: no entry.
  apply(.printJSON(type: "ItemSend", data: [], receiving: 2,
                   item: NetworkItem(item: 5, location: 11, player: 2, flags: 0)), to: &state, now: now)
  #expect(state.activity.count == 2)

  // Own-world item: one received entry, from yourself.
  apply(.printJSON(type: "ItemSend", data: [], receiving: 1,
                   item: NetworkItem(item: 5, location: 10, player: 1, flags: 0)), to: &state, now: now)
  #expect(state.activity.count == 3)
  #expect(state.activity[0].kind == .received)
  #expect(state.activity[0].otherPlayer == "Bridge")
}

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

@Test func activityIsCappedAtTwoHundredWithUniqueIDs() {
  var state = makeBase()
  for _ in 0..<201 {
    apply(.printJSON(type: "ItemSend", data: [], receiving: 1,
                     item: NetworkItem(item: 5, location: 10, player: 2, flags: 0)), to: &state, now: now)
  }
  #expect(state.activity.count == 200)
  #expect(Set(state.activity.map(\.id)).count == 200)
  #expect(state.activity[0].id == 200)
}

@Test func refusalIsPlainWords() {
  #expect(refusalMessage(["InvalidSlot"]) == "No player with that name is in this room.")
  #expect(refusalMessage(["InvalidPassword"]) == "That password isn't right.")
  #expect(refusalMessage(["IncompatibleVersion"]) == "This room needs a different Archipelago version.")
  #expect(refusalMessage(["InvalidGame"]) == "That player is in a different game.")
  #expect(refusalMessage(["Mystery"]) == "The room refused the connection (Mystery).")

  var state = makeBase()
  apply(.connectionRefused(errors: ["InvalidSlot"]), to: &state, now: now)
  #expect(state.status == .refused("No player with that name is in this room."))
}

@Test func finishedWhenEverythingChecked() {
  var state = makeBase()
  #expect(state.finished == false)
  apply(.roomUpdate(checked: [11, 12]), to: &state, now: now)
  #expect(state.doneCount == 3)
  #expect(state.finished == true)
  #expect(SessionState().finished == false)
}

@Test func sampleDataMatchesTheMockup() {
  let sample = SampleData.emerald
  #expect((sample.doneCount, sample.totalCount) == (61, 194))
  #expect(sample.status == .connected)
  #expect(sample.game == "Pokemon Emerald")
  #expect(sample.slotName == "Bridge")
  #expect(sample.room == "archipelago.gg:38281")
  #expect(sample.items.count == 6)
  #expect(sample.activity.count == 5)
}
