import Foundation

/// A room page on an Archipelago web host, such as `https://archipelago.gg/room/<id>`.
public struct RoomLink: Equatable, Sendable {
  public let page: URL
  public let host: String   // the game server runs on the same host as the web page
  public let id: String

  /// The page without query or trailing slash, so one room is remembered once however its link was typed.
  public var canonical: String {
    var parts = URLComponents(url: page, resolvingAgainstBaseURL: false)!
    parts.path = "/room/\(id)"
    parts.query = nil
    parts.fragment = nil
    return parts.string!
  }

  /// The web host's read-only status endpoint: player list and the room's current port.
  public var statusURL: URL {
    var parts = URLComponents(url: page, resolvingAgainstBaseURL: false)!
    parts.path = "/api/room_status/\(id)"
    parts.query = nil
    return parts.url!
  }
}

/// What the player pasted on the Join screen.
public enum JoinTarget: Equatable, Sendable {
  case link(RoomLink)
  case address(String)   // host:port, as the room page's "/connect" line shows it
}

/// Reads a room link (scheme optional) or a plain address. A `/connect ` prefix, copied from a room page, is dropped.
public func parseJoinTarget(_ input: String) -> JoinTarget? {
  var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
  if text.lowercased().hasPrefix("/connect ") { text = String(text.dropFirst(9)).trimmingCharacters(in: .whitespaces) }
  if text.isEmpty { return nil }
  let lower = text.lowercased()
  let isWeb = lower.hasPrefix("http://") || lower.hasPrefix("https://")
  if isWeb || lower.contains("/room/") {
    guard let page = URL(string: isWeb ? text : "https://" + text), let host = page.host, !host.isEmpty else { return nil }
    let path = page.pathComponents.filter { $0 != "/" }
    guard path.count == 2, path[0] == "room", !path[1].isEmpty else { return nil }
    return .link(RoomLink(page: page, host: host, id: path[1]))
  }
  return normalizeAddress(text).isEmpty ? nil : .address(text)
}

/// The fields of `/api/room_status/<id>` that joining needs.
public struct RoomStatus: Decodable, Equatable, Sendable {
  public struct Player: Equatable, Sendable, Hashable {
    public let name: String
    public let game: String
    public init(name: String, game: String) { self.name = name; self.game = game }
  }
  public let players: [Player]
  public let port: Int   // 0 before the room first starts, -1 if it failed to start

  enum CodingKeys: String, CodingKey { case players, last_port }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    players = try c.decode([[String]].self, forKey: .players).compactMap { pair in
      pair.count >= 2 ? Player(name: pair[0], game: pair[1]) : nil
    }
    port = try c.decodeIfPresent(Int.self, forKey: .last_port) ?? 0
  }
}

public enum JoinError: Error, Equatable, Sendable {
  case notFound, offline, starting, failedToStart, unexpected

  public var message: String {
    switch self {
    case .notFound: "That room doesn't exist. Check the link with your host; old rooms are deleted after a while."
    case .offline: "Couldn't reach the website. Check your internet connection and try again."
    case .starting: "The room is waking up. Try again in a few seconds."
    case .failedToStart: "The room couldn't start on the website. Ask your host to open the room page and check it."
    case .unexpected: "The website sent something unexpected. Try again, or ask your host for the room address."
    }
  }
}

public typealias Fetch = @Sendable (URL) async throws -> (Data, URLResponse)

/// Wakes the room (opening its page starts a sleeping room, as in a browser), then reads its port and players.
public func fetchRoom(
  _ link: RoomLink, fetch: Fetch = { try await URLSession.shared.data(from: $0) }
) async throws(JoinError) -> (address: String, players: [RoomStatus.Player]) {
  _ = try await get(link.page, fetch)
  let data = try await get(link.statusURL, fetch)
  guard let status = try? JSONDecoder().decode(RoomStatus.self, from: data) else { throw .unexpected }
  guard status.port != -1 else { throw .failedToStart }
  guard status.port > 0 else { throw .starting }
  return ("\(link.host):\(status.port)", status.players)
}

private func get(_ url: URL, _ fetch: Fetch) async throws(JoinError) -> Data {
  let data: Data, response: URLResponse
  do { (data, response) = try await fetch(url) } catch let error as URLError {
    throw error.code == .badServerResponse ? .unexpected : .offline
  } catch { throw .unexpected }
  switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
  case 200: return data
  case 404: throw .notFound
  default: throw .unexpected
  }
}

/// A patch file from the host, such as `.apemerald` or `.aplttp`: every Archipelago patch ending is ".ap" plus
/// two or more letters, which leaves out `.app` and `.apk`. `.apworld` is a game add-on, not a patch.
public func isPatchFile(_ url: URL) -> Bool {
  let ext = url.pathExtension.lowercased()
  return url.isFileURL && ext.hasPrefix("ap") && ext.count >= 4 && ext != "apworld"
}

/// A room the player joined before, newest first on Home.
public struct RecentRoom: Codable, Equatable, Identifiable, Sendable {
  public var target: String   // the link or address the player gave, so Resume finds the room's current port
  public var name: String
  public var game: String
  public var id: String { target + "\n" + name }
  public init(target: String, name: String, game: String) { self.target = target; self.name = name; self.game = game }
}

/// Puts `room` first, dropping its older copy, keeping at most `limit`.
public func remember(_ room: RecentRoom, in list: [RecentRoom], limit: Int = 5) -> [RecentRoom] {
  Array(([room] + list.filter { $0.id != room.id }).prefix(limit))
}
