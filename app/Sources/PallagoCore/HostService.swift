import Foundation
import Observation

/// One player found in a player file.
public struct HostPlayer: Equatable, Sendable, Identifiable {
  public var file: URL
  public var name: String
  public var game: String
  public var id: String { file.path + "\n" + name }
  public init(file: URL, name: String, game: String) { (self.file, self.name, self.game) = (file, name, game) }
}

public enum HostRoute: Equatable, Sendable {
  case website                         // archipelago.gg runs the game
  case thisMac(password: String)       // this Mac runs it, reachable from the network; "" means no password
}

public struct HostedGame: Equatable, Sendable {
  public var link: String              // what to send friends
  public var address: String           // the room address, shown alongside the link
  public var joinAddress: String       // where this Mac's own client connects
  public var password: String?
  public var onThisMac: Bool
}

public enum HostPhase: Equatable, Sendable {
  case collecting
  case reading                         // reading newly added files
  case creating(String)                // progress, in plain words
  case hosted(HostedGame)
  case failed(String, player: String?)
}

/// One line from `helper/host.py`; see the protocol at the top of that script.
public enum HostEvent: Equatable, Sendable {
  case players([HostPlayer], problems: [String])
  case progress(String)
  case generated(URL)
  case room(url: String, address: String)
  case serving(port: Int, addresses: [String])
  case error(String, player: String?)
}

public func decodeHostEvent(_ line: String) -> HostEvent? {
  struct Player: Decodable { let file: String; let name: String; let game: String }
  struct Problem: Decodable { let message: String }
  struct Wire: Decodable {
    let event: String
    let players: [Player]?, problems: [Problem]?
    let message: String?, player: String?, path: String?, url: String?, address: String?
    let port: Int?, addresses: [String]?
  }
  guard let w = try? JSONDecoder().decode(Wire.self, from: Data(line.utf8)) else { return nil }
  switch w.event {
  case "players":
    let players = (w.players ?? []).map { HostPlayer(file: URL(fileURLWithPath: $0.file), name: $0.name, game: $0.game) }
    return .players(players, problems: (w.problems ?? []).map(\.message))
  case "progress": return w.message.map(HostEvent.progress)
  case "generated": return w.path.map { .generated(URL(fileURLWithPath: $0)) }
  case "room":
    guard let url = w.url, let address = w.address else { return nil }
    return .room(url: url, address: address)
  case "serving": return w.port.map { .serving(port: $0, addresses: w.addresses ?? []) }
  case "error": return .error(w.message ?? HostService.Note.failed, player: w.player)
  default: return nil
  }
}

/// Collects player files, creates a game from them, and hosts it on archipelago.gg or on this Mac.
/// Every step runs `host.py` through `launch`; only the local server stays running.
@MainActor @Observable public final class HostService {
  public enum Note {
    public static let missingHelper = "Pallago can't host games: its hosting helper isn't installed."
    public static let failed = "Something went wrong creating the game."
    public static let serverStopped = "The game on this Mac stopped unexpectedly."
    public static let slowStart = "The game on this Mac didn't start in time."
  }

  public private(set) var players: [HostPlayer] = []
  public private(set) var problems: [String] = []
  public private(set) var phase: HostPhase = .collecting

  public typealias Launch = @MainActor (_ arguments: [String]) throws -> HelperChannel?
  private let launch: Launch
  private let workspace: URL
  private let startDeadline: Duration
  private let sleep: @Sendable (Duration) async -> Void
  private var channel: HelperChannel?   // the running host.py, if any
  private var run = 0            // bumped by create/stop; a step holding an older number drops its result

  /// `workspace` holds one folder per created game (generated files and the local server's save).
  public init(launch: @escaping Launch, workspace: URL, startDeadline: Duration = .seconds(120),
              sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
    self.launch = launch
    self.workspace = workspace
    self.startDeadline = startDeadline
    self.sleep = sleep
  }

  public var busy: Bool {
    switch phase {
    case .reading, .creating: true
    default: false
    }
  }

  /// Reads the files and adds their players; files already added are skipped.
  public func add(_ files: [URL]) async {
    let fresh = files.filter { f in !players.contains { $0.file == f } }
    guard !fresh.isEmpty, !busy, !isHosted else { return }
    phase = .reading
    problems = []
    let last = await oneShot(["inspect"] + fresh.map(\.path), run: run)
    switch last {
    case .players(let found, let notes):
      players += found
      problems = notes
      phase = .collecting
    case .error(let message, _): phase = .failed(message, player: nil)
    case nil: if phase == .reading { phase = .failed(Note.failed, player: nil) }
    default: phase = .collecting
    }
  }

  /// Removes every player read from that player's file.
  public func remove(_ player: HostPlayer) {
    guard !busy, !isHosted else { return }
    players.removeAll { $0.file == player.file }
    if case .failed = phase { phase = .collecting }
  }

  public func create(_ route: HostRoute) async {
    guard !players.isEmpty, !busy, !isHosted else { return }
    run += 1
    let mine = run
    let files = Array(Set(players.map(\.file))).sorted { $0.path < $1.path }
    let folder = workspace.appendingPathComponent(Self.folderName())
    phase = .creating("Creating the game…")
    guard case .generated(let game)? = await step(["generate", "--out", folder.path] + files.map(\.path), run: mine) else { return }
    switch route {
    case .website:
      guard case .room(let url, let address)? = await step(["upload", game.path], run: mine) else { return }
      phase = .hosted(HostedGame(link: url, address: address, joinAddress: address, password: nil, onThisMac: false))
    case .thisMac(let password):
      await serve(game, password: password, run: mine)
    }
  }

  /// Stops a game hosted on this Mac (a website room keeps running on the site) and goes back to the player list.
  public func stop() {
    run += 1
    channel?.stop()
    channel = nil
    if busy || isHosted { phase = .collecting }
  }

  /// Starts over with no players.
  public func reset() {
    stop()
    players = []
    problems = []
    phase = .collecting
  }

  private var isHosted: Bool { if case .hosted = phase { true } else { false } }

  /// Runs one step; on an error or a missing result sets `.failed` and returns nil.
  private func step(_ arguments: [String], run mine: Int) async -> HostEvent? {
    let last = await oneShot(arguments, run: mine)
    guard mine == run else { return nil }
    switch last {
    case .error(let message, let player)?: phase = .failed(message, player: player); return nil
    case nil: if case .failed = phase {} else { phase = .failed(Note.failed, player: nil) }; return nil
    default: return last
    }
  }

  /// Launches host.py and returns its last event, showing progress events as they come.
  private func oneShot(_ arguments: [String], run mine: Int) async -> HostEvent? {
    let opened: HelperChannel
    do {
      guard let launched = try launch(arguments) else { phase = .failed(Note.missingHelper, player: nil); return nil }
      opened = launched
    } catch { phase = .failed(Note.failed, player: nil); return nil }
    channel = opened
    defer { if (channel as AnyObject) === (opened as AnyObject) { channel = nil } }
    var last: HostEvent?
    for await line in opened.lines {
      guard let event = decodeHostEvent(line) else { continue }
      if case .progress(let message) = event, mine == run { phase = .creating(message) }
      last = event
    }
    return last
  }

  private func serve(_ game: URL, password: String, run mine: Int) async {
    phase = .creating("Starting the game on this Mac…")
    var arguments = ["serve", game.path, "--host", "0.0.0.0", "--port", "38281"]
    if !password.isEmpty { arguments += ["--password", password] }
    let opened: HelperChannel
    do {
      guard let launched = try launch(arguments) else { phase = .failed(Note.missingHelper, player: nil); return }
      opened = launched
    } catch { phase = .failed(Note.failed, player: nil); return }
    channel = opened
    Task { @MainActor [weak self, sleep, startDeadline] in
      await sleep(startDeadline)
      guard let self, mine == self.run, case .creating = self.phase else { return }
      self.fail(Note.slowStart)
    }
    for await line in opened.lines {
      guard mine == run else { return }
      switch decodeHostEvent(line) {
      case .serving(let port, let addresses)?:
        let lan = addresses.first.map { "\($0):\(port)" }
        phase = .hosted(HostedGame(link: lan ?? "127.0.0.1:\(port)", address: lan ?? "127.0.0.1:\(port)",
                                   joinAddress: "127.0.0.1:\(port)", password: password.isEmpty ? nil : password,
                                   onThisMac: true))
      case .error(let message, let player)?:
        fail(message, player: player)
        return
      default: continue
      }
    }
    if mine == run { fail(Note.serverStopped) }
  }

  private func fail(_ message: String, player: String? = nil) {
    run += 1
    channel?.stop()
    channel = nil
    phase = .failed(message, player: player)
  }

  private static func folderName() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HHmmss"
    return f.string(from: Date()) + " " + UUID().uuidString.prefix(4)
  }
}
