import Foundation

public protocol HelperChannel: Sendable {
  func send(_ line: String) throws                 // appends "\n"
  var lines: AsyncStream<String> { get }           // finishes when the process exits
  func stop()                                       // closes stdin, then terminates
}

public struct HelperConfig: Sendable {
  public var executable: URL
  public var arguments: [String]
  public var workingDirectory: URL
  public var environment: [String: String]

  public init(executable: URL, arguments: [String], workingDirectory: URL, environment: [String: String]) {
    self.executable = executable
    self.arguments = arguments
    self.workingDirectory = workingDirectory
    self.environment = environment
  }

  // Used by `swift run`; the app bundle uses `bundled`.
  public static func development() -> HelperConfig? {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { repo.deleteLastPathComponent() }
    let dev = repo.appendingPathComponent("helper/.dev")
    let python = dev.appendingPathComponent("venv/bin/python")
    let archipelago = dev.appendingPathComponent("Archipelago")
    let script = repo.appendingPathComponent("helper/availability_helper.py")
    let fm = FileManager.default
    guard [python, archipelago, script].allSatisfy({ fm.fileExists(atPath: $0.path) }) else { return nil }
    // An inherited PYTHONHOME/PYTHONPATH would point the venv's Python at the wrong libraries.
    var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("PYTHON") }
    env["SKIP_REQUIREMENTS_UPDATE"] = "1"
    env["PYTHONPATH"] = archipelago.path
    return HelperConfig(executable: python, arguments: [script.path], workingDirectory: archipelago, environment: env)
  }

  /// The helper and its bundled Python inside an app's Resources; nil unless all three exist.
  /// The environment mirrors `packaging/smoke.py`, which checks the same setup before release.
  public static func bundled(resources: URL, userDirectory: URL,
                             inherited: [String: String] = ProcessInfo.processInfo.environment) -> HelperConfig? {
    let python = resources.appendingPathComponent("python/bin/python3.13")
    let archipelago = resources.appendingPathComponent("Archipelago")
    let script = resources.appendingPathComponent("helper/availability_helper.py")
    let fm = FileManager.default
    guard [python, archipelago, script].allSatisfy({ fm.fileExists(atPath: $0.path) }) else { return nil }
    var env = inherited.filter { !$0.key.hasPrefix("PYTHON") }
    env.merge([
      "SKIP_REQUIREMENTS_UPDATE": "1",
      "PYTHONPATH": archipelago.path,
      "PYTHONNOUSERSITE": "1",
      "PYTHONDONTWRITEBYTECODE": "1",
      "PALLAGO_AP_USER_DIR": userDirectory.path,
    ]) { _, new in new }
    return HelperConfig(executable: python, arguments: [script.path], workingDirectory: userDirectory, environment: env)
  }
}

public struct HelperClosed: Error {}

public final class HelperProcess: HelperChannel, @unchecked Sendable {
  public let lines: AsyncStream<String>
  private let process = Process()
  private let stdin = Pipe()
  private let lock = NSLock()
  private var closed = false
  private let writer = DispatchQueue(label: "pallago.helper.stdin")
  private var reader: Task<Void, Never>?

  private init(_ config: HelperConfig) throws {
    let stdout = Pipe()
    process.executableURL = config.executable
    process.arguments = config.arguments
    process.currentDirectoryURL = config.workingDirectory
    process.environment = config.environment
    process.standardInput = stdin
    process.standardOutput = stdout
    let (stream, continuation) = AsyncStream<String>.makeStream()
    lines = stream
    signal(SIGPIPE, SIG_IGN)   // a write to a dead helper must throw, not kill the app
    try process.run()
    reader = Task {
      do { for try await line in stdout.fileHandleForReading.bytes.lines { continuation.yield(line) } } catch {}
      continuation.finish()
    }
  }

  public static func launch(_ config: HelperConfig) throws -> HelperChannel { try HelperProcess(config) }

  public func send(_ line: String) throws {
    if lock.withLock({ closed }) { throw HelperClosed() }
    let data = Data((line + "\n").utf8)
    let handle = stdin.fileHandleForWriting
    writer.async { [self] in
      do { try handle.write(contentsOf: data) } catch { stop() }
    }
  }

  public func stop() {
    let first = lock.withLock { defer { closed = true }; return !closed }
    guard first else { return }
    // Terminate first: a write blocked on a full pipe only returns once the reader is gone.
    if process.isRunning { process.terminate() }
    let handle = stdin.fileHandleForWriting
    writer.async { try? handle.close() }
  }
}

@MainActor public final class AvailabilityService {
  private struct Key: Equatable {
    var game: String, slot: Int, team: Int, slotName: String, slotData: JSONValue, locations: Set<Int>
  }

  private let store: SessionStore
  private let launch: @MainActor () throws -> HelperChannel?
  private var channel: HelperChannel?
  private var key: Key?
  private var token = 0          // identifies the current channel; readers holding an older token are ignored
  private var itemsSent = 0
  private var awaiting = 0       // items requests sent without a reply yet
  private var replies = 0        // events decoded on the current token
  private let replyDeadline: Duration
  private let sleep: @Sendable (Duration) async throws -> Void

  public init(store: SessionStore, launch: @escaping @MainActor () throws -> HelperChannel?,
              replyDeadline: Duration = .seconds(30),
              sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
    self.store = store
    self.launch = launch
    self.replyDeadline = replyDeadline
    self.sleep = sleep
  }

  public func sessionChanged() {
    let s = store.state
    guard s.status == .connected, !s.game.isEmpty else { return }
    let wanted = Key(game: s.game, slot: s.slot, team: s.team, slotName: s.slotName, slotData: s.slotData, locations: s.allLocations)
    if wanted == key {
      if channel != nil, s.items.count != itemsSent { sendItems(s) }
      return
    }
    retire()
    key = wanted   // kept after launch nil/throw or helper exit: no relaunch on every frame; a new connect() retries
    store.state.availability = .working
    let opened: HelperChannel?
    do { opened = try launch() } catch { store.state.availability = .off(AvailabilityNote.failed); return }
    guard let opened else { store.state.availability = .off(AvailabilityNote.missingHelper); return }
    channel = opened
    let mine = token
    Task { @MainActor [weak self] in
      for await line in opened.lines { self?.handle(line, token: mine) }
      self?.ended(token: mine)
    }
    do {
      try opened.send(try encodeHelperRequest(.start(
        game: s.game, slot: s.slot, slotName: s.slotName, team: s.team, slotData: s.slotData, locations: Array(s.allLocations))))
      try sendItemsThrowing(s)
    } catch { fail() }
  }

  public func stop() {
    retire()
    key = nil
    store.state.availability = .off("")
  }

  /// Invalidates the token before stopping the channel, so its stream ending is not mistaken for a crash.
  private func retire() {
    token += 1
    let old = channel
    channel = nil
    itemsSent = 0
    awaiting = 0
    replies = 0
    old?.stop()
  }

  private func sendItems(_ s: SessionState) {
    do { try sendItemsThrowing(s) } catch { fail() }
  }

  private func sendItemsThrowing(_ s: SessionState) throws {
    try channel?.send(try encodeHelperRequest(.items(s.items.map(\.network))))
    itemsSent = s.items.count
    awaiting += 1
    armDeadline()
  }

  private func armDeadline() {
    let (t, r) = (token, replies)
    Task { @MainActor [weak self, sleep, replyDeadline] in
      guard (try? await sleep(replyDeadline)) != nil else { return }
      self?.deadlinePassed(token: t, repliesAtArm: r)
    }
  }

  private func deadlinePassed(token t: Int, repliesAtArm r: Int) {
    if t == token && awaiting > 0 && replies == r { fail() }
  }

  private func fail() {
    retire()
    store.state.availability = .off(AvailabilityNote.failed)
  }

  private func handle(_ line: String, token mine: Int) {
    guard mine == token, let event = decodeHelperEvent(line) else { return }
    replies += 1
    switch event {
    case .available:
      awaiting = max(0, awaiting - 1)
      if awaiting > 0 { armDeadline() }   // the next outstanding request needs its own deadline
    case .unavailable: awaiting = 0
    }
    apply(event, to: &store.state)
    // The helper ignores every later request after "unavailable"; stop it (key stays: no relaunch until it changes).
    if case .unavailable = event { retire() }
  }

  private func ended(token mine: Int) {
    guard mine == token else { return }
    fail()
  }
}
