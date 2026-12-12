import Foundation

public enum ConnectionStatus: Equatable, Sendable { case idle, connecting, connected, reconnecting, refused(String) }

public struct ReceivedItem: Identifiable, Equatable, Sendable {
  public var id: Int  // position in the received list
  public var name: String
  public var from: String
  public var network: NetworkItem

  public init(id: Int, name: String, from: String, network: NetworkItem) {
    self.id = id
    self.name = name
    self.from = from
    self.network = network
  }
}

public struct Activity: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable { case received, sent }
  public var id: Int
  public var kind: Kind
  public var item: String
  public var otherPlayer: String
  public var at: Date

  public init(id: Int, kind: Kind, item: String, otherPlayer: String, at: Date) {
    self.id = id
    self.kind = kind
    self.item = item
    self.otherPlayer = otherPlayer
    self.at = at
  }
}

public struct SessionState: Equatable, Sendable {
  public var status: ConnectionStatus = .idle
  public var room = ""            // the address the user connected to
  public var game = ""; public var slotName = ""
  public var slot = 0; public var team = 0
  public var players: [Int: String] = [:]            // slot -> alias
  public var slotGames: [Int: String] = [:]
  public var data: [String: GameData] = [:]
  public var allLocations: Set<Int> = []; public var checked: Set<Int> = []
  public var items: [ReceivedItem] = []
  public var activity: [Activity] = []               // newest first, capped at 200
  public var slotData: JSONValue = .null             // from Connected; the helper needs it to build its world
  public var availability: Availability = .off("")
  public var needsSync = false                       // set when a ReceivedItems index leaves a gap
  fileprivate var itemsLoaded = false                // true once a ReceivedItems list has arrived; later console items count as activity
  fileprivate var justConnected = false              // the server sends the item list right after Connected, and only if there are items
  fileprivate var nextActivityID = 0                 // keeps activity ids unique after the cap trims entries

  public var regions: [Region] {
    let idToName = Dictionary(
      (data[game]?.location_name_to_id ?? [:]).map { ($0.value, $0.key) },
      uniquingKeysWith: { first, _ in first })
    let names = Dictionary(uniqueKeysWithValues: allLocations.map { id in
      (id, idToName[id] ?? "Location \(id)")
    })
    return buildRegions(names: names, checked: checked, available: available)
  }

  public var available: Set<Int> {
    guard case .ready(let ids) = availability else { return [] }
    return ids.intersection(allLocations).subtracting(checked)
  }

  public var doneCount: Int { allLocations.intersection(checked).count }
  public var totalCount: Int { allLocations.count }
  public var finished: Bool { totalCount > 0 && doneCount == totalCount }

  public init() {}
}

public func apply(_ packet: ServerPacket, to state: inout SessionState, now: Date) {
  if state.justConnected {
    state.justConnected = false
    if case .receivedItems = packet {} else { state.itemsLoaded = true }   // no list followed: the slot has no items yet
  }
  switch packet {
  case .roomInfo:
    break

  case .dataPackage(let games):
    state.data.merge(games) { _, new in new }

  case .connected(let team, let slot, let players, let missing, let checked, let slotGames, let slotData):
    state.team = team
    state.slot = slot
    state.players = Dictionary(players.filter { $0.team == team }.map { ($0.slot, $0.alias) },
                               uniquingKeysWith: { first, _ in first })
    state.slotGames = slotGames
    state.slotData = slotData
    state.game = slotGames[slot] ?? ""
    state.slotName = state.players[slot] ?? ""
    state.checked = Set(checked)
    state.allLocations = Set(missing).union(checked)
    state.status = .connected
    state.justConnected = true

  case .roomUpdate(let checked):
    state.checked.formUnion(checked ?? [])

  case .receivedItems(let index, let incoming):
    let old = state.items.count
    if index == 0 { state.items = [] }
    guard index == state.items.count else {
      state.needsSync = true
      return
    }
    for item in incoming {
      state.items.append(ReceivedItem(
        id: state.items.count,
        name: itemName(item.item, game: state.game, data: state.data),
        from: state.players[item.player] ?? "Server",
        network: item))
    }
    // Items with location < 0 come from the server console (/send, !getitem) and have no ItemSend line.
    if state.itemsLoaded {
      for (offset, item) in incoming.enumerated() where item.location < 0 && index + offset >= old {
        let stored = state.items[index + offset]
        record(.received, item: stored.name, otherPlayer: stored.from, at: now, in: &state)
      }
    }
    state.itemsLoaded = true

  case .printJSON(let type, _, let receiving, let item):
    guard type == "ItemSend", let receiving, let item else { return }
    let name = itemName(item.item, game: state.slotGames[receiving], data: state.data)
    if receiving == state.slot {
      record(.received, item: name, otherPlayer: state.players[item.player] ?? "Server", at: now, in: &state)
    } else if item.player == state.slot {
      record(.sent, item: name, otherPlayer: state.players[receiving] ?? "Server", at: now, in: &state)
    }

  case .connectionRefused(let errors):
    state.status = .refused(refusalMessage(errors))

  case .unknown:
    break
  }
}

public func refusalMessage(_ errors: [String]) -> String {
  switch errors.first ?? "" {
  case "InvalidSlot": return "No player with that name is in this room."
  case "InvalidPassword": return "That password isn't right."
  case "IncompatibleVersion": return "This room needs a different Archipelago version."
  case "InvalidGame": return "That player is in a different game."
  default: return "The room refused the connection (\(errors.joined(separator: ", ")))."
  }
}

private func itemName(_ id: Int, game: String?, data: [String: GameData]) -> String {
  guard let game, let name = data[game]?.item_name_to_id.first(where: { $0.value == id })?.key else {
    return "Item \(id)"
  }
  return name
}

private func record(_ kind: Activity.Kind, item: String, otherPlayer: String, at now: Date, in state: inout SessionState) {
  state.activity.insert(Activity(id: state.nextActivityID, kind: kind, item: item, otherPlayer: otherPlayer, at: now), at: 0)
  state.nextActivityID += 1
  if state.activity.count > 200 { state.activity.removeLast() }
}
