import Foundation
@testable import MacipelagoCore

let now = Date(timeIntervalSince1970: 0)

func makeBase() -> SessionState {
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
