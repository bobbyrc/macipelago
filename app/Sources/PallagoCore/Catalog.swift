import Foundation

// Wire types for helper/catalog.py; its docstring is the protocol.

public struct CatalogGames: Codable, Equatable, Sendable {
  public var version: String
  public var games: [String]
}

public struct GameOptions: Codable, Equatable, Sendable {
  public var game: String
  public var groups: [GameOptionGroup]
}

public struct GameOptionGroup: Codable, Equatable, Sendable {
  public var name: String
  public var collapsed: Bool
  public var options: [GameOption]

  public init(name: String, collapsed: Bool, options: [GameOption]) {
    self.name = name
    self.collapsed = collapsed
    self.options = options
  }
}

public struct GameOption: Codable, Equatable, Sendable, Identifiable {
  public enum Kind: String, Codable, Sendable { case toggle, choice, range, text }
  public struct Named: Codable, Equatable, Sendable {
    public var value: JSONValue
    public var label: String
  }

  public var key: String
  public var name: String
  public var description: String
  public var type: Kind
  public var `default`: JSONValue
  public var choices: [Named]?  // choice: the values; text: suggestions
  public var min: Int?
  public var max: Int?
  public var named: [Named]?  // range: values with a name, such as "random" or "normal"
  public var id: String { key }

  public init(key: String, name: String, description: String = "", type: Kind, default: JSONValue,
              choices: [Named]? = nil, min: Int? = nil, max: Int? = nil, named: [Named]? = nil) {
    self.key = key
    self.name = name
    self.description = description
    self.type = type
    self.default = `default`
    self.choices = choices
    self.min = min
    self.max = max
    self.named = named
  }
}

private struct PlayerFileReply: Decodable { let yaml: String }
private struct CatalogProblem: Decodable { let error: String }

public enum CatalogError: Error, Equatable {
  case missingHelper
  case rejected(String)  // a plain sentence from catalog.py, fit to show as is
  case failed(String)  // a crash or bad reply; the detail is for logs

  public var message: String {
    switch self {
    case .missingHelper: "Pallago's copy of Archipelago isn't installed, so it can't make player files."
    case .rejected(let text): text
    case .failed: "Something went wrong while talking to Archipelago. Try again."
    }
  }
}

/// Runs `catalog.py`, one process per request, and caches the game list per Archipelago version.
public struct Catalog: Sendable {
  /// Runs the script with these arguments and stdin, returning its stdout.
  public typealias Runner = @Sendable (_ arguments: [String], _ input: Data?) async throws -> Data

  private let run: Runner
  private let cacheFile: URL?

  /// `cacheFile` holds the game list; pass a path that names the Archipelago version, or nil to skip caching.
  public init(cacheFile: URL?, run: @escaping Runner) {
    self.cacheFile = cacheFile
    self.run = run
  }

  public func games() async throws -> [String] {
    if let cacheFile, let data = try? Data(contentsOf: cacheFile),
       let cached = try? JSONDecoder().decode(CatalogGames.self, from: data) {
      return cached.games
    }
    let data = try await run(["games"], nil)
    let reply: CatalogGames = try decode(data)
    if let cacheFile {
      try? FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? JSONEncoder().encode(reply).write(to: cacheFile, options: .atomic)
    }
    return reply.games
  }

  public func options(for game: String) async throws -> GameOptions {
    try decode(try await run(["options", game], nil))
  }

  /// The settings file's text, once Archipelago's generator has accepted it.
  public func playerFile(game: String, name: String, options: [String: JSONValue]) async throws -> String {
    let request = JSONValue.object(["game": .string(game), "name": .string(name), "options": .object(options)])
    return try decode(try await run(["write"], try JSONEncoder().encode(request)), as: PlayerFileReply.self).yaml
  }

  private func decode<T: Decodable>(_ data: Data, as: T.Type = T.self) throws -> T {
    if let problem = try? JSONDecoder().decode(CatalogProblem.self, from: data) { throw CatalogError.rejected(problem.error) }
    do { return try JSONDecoder().decode(T.self, from: data) } catch {
      throw CatalogError.failed("bad reply: \(String(decoding: data.prefix(300), as: UTF8.self))")
    }
  }
}

extension Catalog {
  /// The bundled catalog inside an .app, or the dev checkout's under `swift run`; nil when neither exists.
  public static func live(bundle: Bundle = .main) -> Catalog? {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let userDirectory = support.appendingPathComponent("Pallago/Archipelago")
    let config: HelperConfig
    if let resources = bundle.resourceURL,
       let bundled = HelperConfig.bundled(resources: resources, userDirectory: userDirectory) {
      config = bundled.running("catalog.py")
    } else if bundle.bundleURL.pathExtension != "app", let dev = HelperConfig.development() {
      config = dev.running("catalog.py")  // an .app never falls back to the dev checkout
    } else {
      return nil
    }
    guard FileManager.default.fileExists(atPath: config.arguments[0]) else { return nil }
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let cacheFile = archipelagoVersion(config).map { caches.appendingPathComponent("Pallago/catalog/\($0)/games.json") }
    return Catalog(cacheFile: cacheFile) { arguments, input in
      try FileManager.default.createDirectory(at: config.workingDirectory, withIntermediateDirectories: true)
      return try await runOnce(config, arguments: arguments, input: input)
    }
  }

  /// `__version__` from the Archipelago on the config's PYTHONPATH, read without starting Python.
  public static func archipelagoVersion(_ config: HelperConfig) -> String? {
    guard let path = config.environment["PYTHONPATH"],
          let source = try? String(contentsOfFile: path + "/Utils.py", encoding: .utf8),
          let match = source.firstMatch(of: /\n__version__ = "([0-9A-Za-z.\-]+)"/) else { return nil }
    return String(match.1)
  }

  /// Runs the script to completion. Stops it after `timeout`; a non-zero exit throws with stderr's tail.
  public static func runOnce(_ config: HelperConfig, arguments: [String], input: Data?,
                             timeout: TimeInterval = 120) async throws -> Data {
    // stdin and stderr are files: no SIGPIPE if the script exits early, and a chatty Archipelago can't stall on a full pipe.
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("pallago-catalog-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let inFile = scratch.appendingPathComponent("in"), errFile = scratch.appendingPathComponent("err")
    try (input ?? Data()).write(to: inFile)
    FileManager.default.createFile(atPath: errFile.path, contents: nil)

    let running = RunningProcess()
    let (status, output): (Int32?, Data) = try await withTaskCancellationHandler {
     try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global().async {
        do {
          let process = Process()
          running.set(process)
          process.executableURL = config.executable
          process.arguments = config.arguments + arguments
          process.currentDirectoryURL = config.workingDirectory
          process.environment = config.environment
          process.standardInput = try FileHandle(forReadingFrom: inFile)
          process.standardError = try FileHandle(forWritingTo: errFile)
          let stdout = Pipe()
          process.standardOutput = stdout
          try process.run()
          if running.wasStopped { process.terminate() }
          let timer = DispatchWorkItem { [process] in process.terminate() }
          DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
          let data = stdout.fileHandleForReading.readDataToEndOfFile()
          process.waitUntilExit()
          timer.cancel()
          let ok = process.terminationReason == .exit
          continuation.resume(returning: (ok ? process.terminationStatus : nil, data))
        } catch {
          continuation.resume(throwing: error)
        }
      }
     }
    } onCancel: { running.stop() }  // a game switch abandons the request; don't leave Python running
    try Task.checkCancellation()
    guard status == 0 else {
      let tail = (try? String(contentsOf: errFile, encoding: .utf8))?.suffix(2000) ?? ""
      let how = status.map { "exited \($0)" } ?? "was stopped"
      throw CatalogError.failed("catalog.py \(arguments.first ?? "") \(how): \(tail)")
    }
    return output
  }
}

/// The process a request started, so cancelling the request can stop it.
private final class RunningProcess: @unchecked Sendable {
  private let lock = NSLock()
  private var process: Process?
  private var stopped = false

  func set(_ process: Process) {
    lock.withLock { self.process = process }  // a stop before run() is caught by the wasStopped check after it
  }

  func stop() {
    lock.withLock {
      stopped = true
      if process?.isRunning == true { process?.terminate() }
    }
  }

  var wasStopped: Bool { lock.withLock { stopped } }
}

/// Archipelago's player-name rules (see `name_problem` in catalog.py), said plainly. nil means the name is fine.
public func playerNameProblem(_ name: String) -> String? {
  let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
  if trimmed.isEmpty { return "Choose a player name." }
  if name != trimmed { return "A player name can't start or end with a space." }
  // Python counts code points, so an emoji with a skin tone counts as two.
  if name.unicodeScalars.count > 16 { return "A player name can be at most 16 characters." }
  if name == "Archipelago" { return "\u{201C}Archipelago\u{201D} is reserved. Choose another player name." }
  if name.contains(where: { "{}%".contains($0) }) { return "A player name can't contain { } or %." }
  return nil
}

/// Splits a game's options into the few shown up front and the rest, which start hidden.
public enum OptionLayout {
  /// Archipelago's own options every game has; most newcomers should leave them alone.
  static let generic: Set<String> = ["progression_balancing", "accessibility"]
  static let commonCount = 8

  /// Common: the first options of the game's first open group (authors list the important ones first),
  /// skipping Archipelago's generic ones. More: everything else, in the game's own groups.
  public static func split(_ groups: [GameOptionGroup]) -> (common: [GameOption], more: [GameOptionGroup]) {
    guard let first = groups.firstIndex(where: { !$0.collapsed }) else { return ([], groups) }
    let common = Array(groups[first].options.filter { !generic.contains($0.key) }.prefix(commonCount))
    let shown = Set(common.map(\.key))
    let more = groups.map { group in
      GameOptionGroup(name: group.name, collapsed: group.collapsed, options: group.options.filter { !shown.contains($0.key) })
    }.filter { !$0.options.isEmpty }
    return (common, more)
  }
}

/// What the player chose last time for one game, so coming back picks up where they left off.
public struct PlayerFileDraft: Codable, Equatable, Sendable {
  public var name: String
  public var changes: [String: JSONValue]  // only options moved off their default
  public var savedTo: String?  // path of the last saved file

  public init(name: String, changes: [String: JSONValue], savedTo: String? = nil) {
    self.name = name
    self.changes = changes
    self.savedTo = savedTo
  }

  public static func load(game: String, from defaults: UserDefaults) -> PlayerFileDraft? {
    defaults.data(forKey: key(game)).flatMap { try? JSONDecoder().decode(PlayerFileDraft.self, from: $0) }
  }

  public func save(game: String, to defaults: UserDefaults) {
    defaults.set(try? JSONEncoder().encode(self), forKey: Self.key(game))
  }

  static func key(_ game: String) -> String { "playerFile.\(game)" }
}

/// The options whose chosen value differs from the default: what the file needs to say.
public func changedOptions(_ values: [String: JSONValue], from groups: [GameOptionGroup]) -> [String: JSONValue] {
  let defaults = Dictionary(groups.flatMap(\.options).map { ($0.key, $0.default) }, uniquingKeysWith: { a, _ in a })
  return values.filter { key, value in defaults[key].map { $0 != value } ?? false }
}

/// A file name for the player's settings, e.g. "Bridge - Pokemon Emerald.yaml".
public func playerFileName(name: String, game: String) -> String {
  let unsafe = CharacterSet(charactersIn: "/:\\?%*|\"<>")
  let clean = "\(name) - \(game)".components(separatedBy: unsafe).joined()
  return clean + ".yaml"
}
