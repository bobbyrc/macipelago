import Foundation

public enum HelperRequest: Equatable, Sendable {
  case start(game: String, slot: Int, slotName: String, team: Int, slotData: JSONValue, locations: [Int])
  case items([NetworkItem])
}

public func encodeHelperRequest(_ request: HelperRequest) throws -> String {
  let value: JSONValue
  switch request {
  case .start(let game, let slot, let slotName, let team, let slotData, let locations):
    value = .object([
      "cmd": .string("start"), "game": .string(game), "slot": .int(slot), "slot_name": .string(slotName),
      "team": .int(team), "slot_data": slotData, "locations": .array(locations.sorted().map { .int($0) }),
    ])
  case .items(let items):
    value = .object([
      "cmd": .string("items"),
      "items": .array(items.map { .array([.int($0.item), .int($0.location), .int($0.player), .int($0.flags)]) }),
    ])
  }
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return String(decoding: try encoder.encode(value), as: UTF8.self)
}

public enum HelperEvent: Equatable, Sendable { case available(Set<Int>), unavailable(reason: String) }

public func decodeHelperEvent(_ line: String) -> HelperEvent? {
  struct Wire: Decodable { let event: String; let locations: [Int]?; let reason: String? }
  guard let wire = try? JSONDecoder().decode(Wire.self, from: Data(line.utf8)) else { return nil }
  switch wire.event {
  case "available": return wire.locations.map { .available(Set($0)) }
  case "unavailable": return .unavailable(reason: wire.reason ?? "failed")
  default: return nil
  }
}

public enum Availability: Equatable, Sendable { case off(String), working, ready(Set<Int>) }  // off("") = nothing to say yet

public enum AvailabilityNote {
  public static let working = "Working out what's available…"
  public static let missingHelper = "Can't show what's available: the availability helper isn't installed."
  public static let noAdapter = "Macipelago can't tell what's available in this game yet."
  public static let optedOut = "This game's authors ask trackers not to show what's available."
  public static let failed = "Couldn't work out what's available for this game."

  public static func forReason(_ reason: String) -> String {
    switch reason {
    case "no_adapter", "unknown_game": noAdapter
    case "opted_out": optedOut
    default: failed
    }
  }
}

public func apply(_ event: HelperEvent, to state: inout SessionState) {
  switch event {
  case .available(let ids): state.availability = .ready(ids)
  case .unavailable(let reason): state.availability = .off(AvailabilityNote.forReason(reason))
  }
}
