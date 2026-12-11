import Foundation
@testable import PallagoCore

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

/// A sleep that suspends until the test calls `fire()`.
final class ManualSleeper: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [CheckedContinuation<Void, Never>] = []
  func sleep(_ d: Duration) async { await withCheckedContinuation { c in lock.withLock { waiting.append(c) } } }
  var pending: Int { lock.withLock { waiting.count } }
  func fireFirst() {
    let first = lock.withLock { waiting.isEmpty ? nil : waiting.removeFirst() }
    first?.resume()
  }
  func fire() {
    let all = lock.withLock { defer { waiting = [] }; return waiting }
    all.forEach { $0.resume() }
  }
}
