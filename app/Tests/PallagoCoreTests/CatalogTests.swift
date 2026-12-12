import Foundation
import Testing
@testable import PallagoCore

private let optionsReply = #"""
{"game": "Pokemon Emerald", "groups": [
 {"name": "Game Options", "collapsed": false, "options": [
  {"key": "progression_balancing", "name": "Progression Balancing", "description": "", "type": "range", "min": 0, "max": 99,
   "named": [{"label": "Normal", "value": 50}], "default": 50},
  {"key": "goal", "name": "Goal", "description": "What you need to do.", "type": "choice",
   "choices": [{"value": "champion", "label": "Champion"}, {"value": "norman", "label": "Norman"}], "default": "champion"},
  {"key": "death_link", "name": "Death Link", "description": "", "type": "toggle", "default": false},
  {"key": "easter_egg", "name": "Easter Egg", "description": "", "type": "text", "choices": [], "default": "EMERALD SECRET"}]},
 {"name": "Item & Location Options", "collapsed": true, "options": [
  {"key": "seed", "name": "Seed", "description": "", "type": "range", "min": 1, "max": 9,
   "named": [{"label": "Random", "value": "random"}], "default": "random"}]}]}
"""#

private final class Calls: @unchecked Sendable {
  private let lock = NSLock()
  private var seen: [([String], Data?)] = []
  func record(_ args: [String], _ input: Data?) { lock.withLock { seen.append((args, input)) } }
  var all: [([String], Data?)] { lock.withLock { seen } }
}

private func fakeCatalog(cacheFile: URL? = nil, reply: String, calls: Calls = Calls()) -> Catalog {
  Catalog(cacheFile: cacheFile) { args, input in
    calls.record(args, input)
    return Data(reply.utf8)
  }
}

private func tempDirectory() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pallago-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

@Test func decodesOptionsIncludingStringDefaults() async throws {
  let options = try await fakeCatalog(reply: optionsReply).options(for: "Pokemon Emerald")
  #expect(options.groups.map(\.name) == ["Game Options", "Item & Location Options"])
  let goal = options.groups[0].options[1]
  #expect(goal.type == .choice && goal.default == .string("champion") && goal.choices?.count == 2)
  #expect(options.groups[0].options[2].default == .bool(false))
  let seed = options.groups[1].options[0]
  #expect(seed.type == .range && seed.min == 1 && seed.max == 9 && seed.default == .string("random"))
  #expect(seed.named?.first == GameOption.Named(value: .string("random"), label: "Random"))
}

@Test func errorRepliesBecomeRejections() async {
  let catalog = fakeCatalog(reply: #"{"error": "A player name can be at most 16 characters."}"#)
  await #expect(throws: CatalogError.rejected("A player name can be at most 16 characters.")) {
    try await catalog.playerFile(game: "G", name: String(repeating: "x", count: 17), options: [:])
  }
  await #expect(throws: CatalogError.self) { try await fakeCatalog(reply: "nonsense").games() }
}

@Test func playerFileSendsTheRequestOnStdin() async throws {
  let calls = Calls()
  let yaml = try await fakeCatalog(reply: #"{"yaml": "name: Bridge\n"}"#, calls: calls)
    .playerFile(game: "Pokemon Emerald", name: "Bridge", options: ["goal": .string("norman")])
  #expect(yaml == "name: Bridge\n")
  let (args, input) = try #require(calls.all.first)
  #expect(args == ["write"])
  let sent = try JSONDecoder().decode(JSONValue.self, from: try #require(input))
  #expect(sent == .object(["game": .string("Pokemon Emerald"), "name": .string("Bridge"),
                           "options": .object(["goal": .string("norman")])]))
}

@Test func gameListIsCachedPerVersionFile() async throws {
  let dir = try tempDirectory()
  defer { try? FileManager.default.removeItem(at: dir) }
  let file = dir.appendingPathComponent("0.6.9/games.json")
  let calls = Calls()
  let reply = #"{"version": "0.6.9", "games": ["A Link to the Past", "Pokemon Emerald"]}"#
  #expect(try await fakeCatalog(cacheFile: file, reply: reply, calls: calls).games() == ["A Link to the Past", "Pokemon Emerald"])
  #expect(try await fakeCatalog(cacheFile: file, reply: reply, calls: calls).games() == ["A Link to the Past", "Pokemon Emerald"])
  #expect(calls.all.count == 1)
}

@Test func runningSwapsOnlyTheScript() throws {
  let resources = try tempDirectory()
  defer { try? FileManager.default.removeItem(at: resources) }
  for dir in ["python/bin", "Archipelago", "helper"] {
    try FileManager.default.createDirectory(at: resources.appendingPathComponent(dir), withIntermediateDirectories: true)
  }
  for file in ["python/bin/python3.13", "helper/availability_helper.py"] {
    FileManager.default.createFile(atPath: resources.appendingPathComponent(file).path, contents: Data())
  }
  let user = resources.appendingPathComponent("user")
  let bundled = try #require(HelperConfig.bundled(resources: resources, userDirectory: user, inherited: [:]))
  let catalog = bundled.running("catalog.py")
  #expect(catalog.arguments == [resources.appendingPathComponent("helper/catalog.py").path])
  #expect(catalog.executable == bundled.executable)
  #expect(catalog.environment == bundled.environment)
  #expect(catalog.workingDirectory == bundled.workingDirectory)
}

@Test func readsArchipelagoVersionWithoutPython() throws {
  let dir = try tempDirectory()
  defer { try? FileManager.default.removeItem(at: dir) }
  try "import x\n\n__version__ = \"0.6.9\"\nversion_tuple = 1\n".write(to: dir.appendingPathComponent("Utils.py"), atomically: true, encoding: .utf8)
  let config = HelperConfig(executable: URL(fileURLWithPath: "/bin/sh"), arguments: [], workingDirectory: dir,
                            environment: ["PYTHONPATH": dir.path])
  #expect(Catalog.archipelagoVersion(config) == "0.6.9")
  #expect(Catalog.archipelagoVersion(HelperConfig(executable: config.executable, arguments: [], workingDirectory: dir, environment: [:])) == nil)
}

@Test func runOnceFeedsStdinAndReportsFailures() async throws {
  let dir = try tempDirectory()
  defer { try? FileManager.default.removeItem(at: dir) }
  let sh = URL(fileURLWithPath: "/bin/sh")
  let echo = HelperConfig(executable: sh, arguments: ["-c", "cat; echo noise >&2"], workingDirectory: dir, environment: [:])
  #expect(try await Catalog.runOnce(echo, arguments: [], input: Data("hello".utf8)) == Data("hello".utf8))
  let failing = HelperConfig(executable: sh, arguments: ["-c", "echo boom >&2; exit 3"], workingDirectory: dir, environment: [:])
  do {
    _ = try await Catalog.runOnce(failing, arguments: ["games"], input: nil)
    Issue.record("expected a failure")
  } catch CatalogError.failed(let detail) {
    #expect(detail.contains("exited 3") && detail.contains("boom"))
  }
  let slow = HelperConfig(executable: sh, arguments: ["-c", "sleep 30"], workingDirectory: dir, environment: [:])
  let started = ContinuousClock.now
  let request = Task { try await Catalog.runOnce(slow, arguments: [], input: nil) }
  try await Task.sleep(for: .milliseconds(200))
  request.cancel()
  await #expect(throws: CancellationError.self) { try await request.value }
  #expect(ContinuousClock.now - started < .seconds(10))  // the process was stopped, not waited out
  let hung = HelperConfig(executable: sh, arguments: ["-c", "sleep 30"], workingDirectory: dir, environment: [:])
  await #expect(throws: CatalogError.self) { try await Catalog.runOnce(hung, arguments: [], input: nil, timeout: 0.2) }
}

/// The real catalog.py on the dev checkout (`mise run setup`); skipped without it.
@Test(.enabled(if: HelperConfig.development() != nil)) func listsGamesThroughTheDevHelper() async throws {
  let config = try #require(HelperConfig.development()).running("catalog.py")
  let catalog = Catalog(cacheFile: nil) { try await Catalog.runOnce(config, arguments: $0, input: $1) }
  #expect(try await catalog.games().contains("Pokemon Emerald"))
  let options = try await catalog.options(for: "Pokemon Emerald")
  #expect(options.groups.flatMap(\.options).contains { $0.key == "goal" && $0.type == .choice })
  let yaml = try await catalog.playerFile(game: "Pokemon Emerald", name: "Bridge", options: ["goal": .string("norman")])
  #expect(yaml.contains("goal: norman") && yaml.contains("name: Bridge"))
  await #expect(throws: CatalogError.rejected("A player name can be at most 16 characters.")) {
    try await catalog.playerFile(game: "Pokemon Emerald", name: String(repeating: "x", count: 17), options: [:])
  }
}

@Test func nameRules() {
  #expect(playerNameProblem("Bridge") == nil)
  #expect(playerNameProblem(String(repeating: "x", count: 16)) == nil)
  #expect(playerNameProblem(String(repeating: "\u{1F44D}\u{1F3FD}", count: 8)) == nil)  // 16 code points
  #expect(playerNameProblem(String(repeating: "\u{1F44D}\u{1F3FD}", count: 9)) != nil)
  for bad in ["", "  ", " Bridge", "Bridge\n", String(repeating: "x", count: 17), "Archipelago", "Ash{number}", "50%"] {
    #expect(playerNameProblem(bad) != nil, "\(bad)")
  }
}

@Test func layoutPutsTheFirstGroupsLeadingOptionsFirst() throws {
  let data = Data(optionsReply.utf8)
  let groups = try JSONDecoder().decode(GameOptions.self, from: data).groups
  let (common, more) = OptionLayout.split(groups)
  #expect(common.map(\.key) == ["goal", "death_link", "easter_egg"])  // generic Archipelago options move to More
  #expect(more.map(\.name) == ["Game Options", "Item & Location Options"])
  #expect(more[0].options.map(\.key) == ["progression_balancing"])
  let many = GameOptionGroup(name: "G", collapsed: false, options: (0..<12).map {
    GameOption(key: "o\($0)", name: "O", type: .toggle, default: .bool(false))
  })
  let split = OptionLayout.split([many])
  #expect(split.common.count == 8 && split.more.first?.options.count == 4)
}

@Test func onlyChangedOptionsAreWritten() throws {
  let groups = try JSONDecoder().decode(GameOptions.self, from: Data(optionsReply.utf8)).groups
  let values: [String: JSONValue] = ["goal": .string("norman"), "death_link": .bool(false), "seed": .int(3), "unknown": .int(1)]
  #expect(changedOptions(values, from: groups) == ["goal": .string("norman"), "seed": .int(3)])
}

@Test func draftsAreRememberedPerGame() throws {
  let suite = "pallago-tests-\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let draft = PlayerFileDraft(name: "Bridge", changes: ["goal": .string("norman")], savedTo: "/tmp/x.yaml")
  draft.save(game: "Pokemon Emerald", to: defaults)
  #expect(PlayerFileDraft.load(game: "Pokemon Emerald", from: defaults) == draft)
  #expect(PlayerFileDraft.load(game: "A Link to the Past", from: defaults) == nil)
}

@Test func fileNamesAreSafe() {
  #expect(playerFileName(name: "Bridge", game: "Pokemon Emerald") == "Bridge - Pokemon Emerald.yaml")
  #expect(playerFileName(name: "a/b:c", game: "Jak and Daxter: The Precursor Legacy") == "abc - Jak and Daxter The Precursor Legacy.yaml")
}
