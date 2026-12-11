import Foundation

public struct NetworkItem: Codable, Equatable, Sendable {
  public var item: Int
  public var location: Int
  public var player: Int
  public var flags: Int

  public init(item: Int, location: Int, player: Int, flags: Int) {
    self.item = item
    self.location = location
    self.player = player
    self.flags = flags
  }
}

public struct NetworkPlayer: Codable, Equatable, Sendable {
  public var team: Int
  public var slot: Int
  public var alias: String
  public var name: String

  public init(team: Int, slot: Int, alias: String, name: String) {
    self.team = team
    self.slot = slot
    self.alias = alias
    self.name = name
  }
}

public struct MessagePart: Codable, Equatable, Sendable {
  public var type: String?
  public var text: String
  public var player: Int?
  public var flags: Int?

  public init(type: String?, text: String, player: Int?, flags: Int?) {
    self.type = type
    self.text = text
    self.player = player
    self.flags = flags
  }
}

public struct GameData: Codable, Equatable, Sendable {
  public var item_name_to_id: [String: Int]
  public var location_name_to_id: [String: Int]

  public init(item_name_to_id: [String: Int], location_name_to_id: [String: Int]) {
    self.item_name_to_id = item_name_to_id
    self.location_name_to_id = location_name_to_id
  }
}

public enum JSONValue: Codable, Equatable, Sendable {
  case null, bool(Bool), int(Int), double(Double), string(String), array([JSONValue]), object([String: JSONValue])

  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() { self = .null }
    else if let v = try? c.decode(Bool.self) { self = .bool(v) }
    else if let v = try? c.decode(Int.self) { self = .int(v) }
    else if let v = try? c.decode(Double.self) { self = .double(v) }
    else if let v = try? c.decode(String.self) { self = .string(v) }
    else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
    else { self = .object(try c.decode([String: JSONValue].self)) }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let v): try c.encode(v)
    case .int(let v): try c.encode(v)
    case .double(let v): try c.encode(v)
    case .string(let v): try c.encode(v)
    case .array(let v): try c.encode(v)
    case .object(let v): try c.encode(v)
    }
  }
}

public enum ServerPacket: Equatable, Sendable {
  case roomInfo(seedName: String, passwordRequired: Bool, games: [String])
  case connected(team: Int, slot: Int, players: [NetworkPlayer], missing: [Int], checked: [Int], slotGames: [Int: String], slotData: JSONValue = .null)  // slot_info[n].game
  case connectionRefused(errors: [String])
  case receivedItems(index: Int, items: [NetworkItem])
  case roomUpdate(checked: [Int]?)
  case printJSON(type: String?, data: [MessagePart], receiving: Int?, item: NetworkItem?)
  case dataPackage(games: [String: GameData])
  case unknown(cmd: String)
}

public func decodePackets(_ text: String) throws -> [ServerPacket] {
  try JSONDecoder().decode([Frame].self, from: Data(text.utf8)).map(\.packet)
}

// One server packet: reads "cmd" first, then decodes only the fields that command uses.
private struct Frame: Decodable {
  let packet: ServerPacket

  private enum Key: String, CodingKey { case cmd }

  init(from decoder: Decoder) throws {
    let cmd = try decoder.container(keyedBy: Key.self).decode(String.self, forKey: .cmd)
    switch cmd {
    case "RoomInfo":
      let m = try RoomInfo(from: decoder)
      packet = .roomInfo(seedName: m.seed_name, passwordRequired: m.password, games: m.games)
    case "Connected":
      let m = try Connected(from: decoder)
      let slotGames = Dictionary(m.slot_info.compactMap { k, v in Int(k).map { ($0, v.game) } },
                                 uniquingKeysWith: { first, _ in first })
      packet = .connected(team: m.team, slot: m.slot, players: m.players, missing: m.missing_locations,
                          checked: m.checked_locations, slotGames: slotGames, slotData: m.slot_data ?? .null)
    case "ConnectionRefused":
      packet = .connectionRefused(errors: try ConnectionRefused(from: decoder).errors ?? [])
    case "ReceivedItems":
      let m = try ReceivedItems(from: decoder)
      packet = .receivedItems(index: m.index, items: m.items)
    case "RoomUpdate":
      packet = .roomUpdate(checked: try RoomUpdate(from: decoder).checked_locations)
    case "PrintJSON":
      let m = try PrintJSON(from: decoder)
      packet = .printJSON(type: m.type, data: m.data, receiving: m.receiving, item: m.item)
    case "DataPackage":
      packet = .dataPackage(games: try DataPackage(from: decoder).data.games)
    default:
      packet = .unknown(cmd: cmd)
    }
  }

  private struct RoomInfo: Decodable { let seed_name: String; let password: Bool; let games: [String] }
  private struct Connected: Decodable {
    let team: Int; let slot: Int; let players: [NetworkPlayer]
    let missing_locations: [Int]; let checked_locations: [Int]
    let slot_info: [String: SlotInfo]
    let slot_data: JSONValue?
    struct SlotInfo: Decodable { let game: String }
  }
  private struct ConnectionRefused: Decodable { let errors: [String]? }
  private struct ReceivedItems: Decodable { let index: Int; let items: [NetworkItem] }
  private struct RoomUpdate: Decodable { let checked_locations: [Int]? }
  private struct PrintJSON: Decodable {
    let type: String?; let data: [MessagePart]; let receiving: Int?; let item: NetworkItem?
  }
  private struct DataPackage: Decodable {
    let data: Payload
    struct Payload: Decodable { let games: [String: GameData] }
  }
}

public enum ClientPacket: Equatable, Sendable {
  case getDataPackage(games: [String])
  case connect(name: String, password: String?, uuid: String)   // fills the fixed values from Global Constraints
  case sync
}

public func encodePackets(_ packets: [ClientPacket]) throws -> String {
  let objects: [[String: Any]] = packets.map { packet in
    switch packet {
    case .getDataPackage(let games):
      return ["cmd": "GetDataPackage", "games": games]
    case .connect(let name, let password, let uuid):
      return [
        "cmd": "Connect",
        "game": "",
        "name": name,
        "password": password ?? NSNull(),
        "uuid": uuid,
        "tags": ["Tracker"],
        "items_handling": 7,
        "slot_data": true,
        "version": ["major": 0, "minor": 6, "build": 9, "class": "Version"],
      ]
    case .sync:
      return ["cmd": "Sync"]
    }
  }
  return String(decoding: try JSONSerialization.data(withJSONObject: objects), as: UTF8.self)
}
