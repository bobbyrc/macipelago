import Foundation
import Testing
@testable import PallagoCore

/// Hands out the given channels in order and records each launch's arguments.
@MainActor private final class HostLauncher {
  var channels: [FakeChannel]
  private(set) var calls: [[String]] = []
  init(_ channels: [FakeChannel]) { self.channels = channels }
  func launch(_ arguments: [String]) -> HelperChannel? {
    calls.append(arguments)
    return channels.isEmpty ? nil : channels.removeFirst()
  }
}

/// A channel that has already printed these lines and exited, like a finished one-shot host.py.
private func finished(_ lines: String...) -> FakeChannel {
  let c = FakeChannel()
  lines.forEach(c.push)
  c.finish()
  return c
}

@MainActor private func eventually(_ cond: () -> Bool) async {
  for _ in 0..<200 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
}

private let workspace = URL(fileURLWithPath: "/tmp/hosted")
private let playersLine = #"{"event":"players","players":[{"file":"/p/ash.yaml","name":"Ash","game":"Pokemon Emerald"},{"file":"/p/misty.yaml","name":"Misty","game":"Pokemon Emerald"}],"problems":[{"file":"/p/bad.yaml","message":"bad.yaml isn't a player file Pallago can read."}]}"#
private let generatedLine = #"{"event":"generated","path":"/tmp/hosted/g/AP_1.zip"}"#

@MainActor private func serviceWithPlayers(_ more: [FakeChannel], sleep: ManualSleeper? = nil) async -> (HostService, HostLauncher) {
  let launcher = HostLauncher([finished(playersLine)] + more)
  let service: HostService
  if let sleep {
    service = HostService(launch: launcher.launch, workspace: workspace, sleep: sleep.sleep)
  } else {
    service = HostService(launch: launcher.launch, workspace: workspace)
  }
  await service.add([URL(fileURLWithPath: "/p/ash.yaml"), URL(fileURLWithPath: "/p/misty.yaml"), URL(fileURLWithPath: "/p/bad.yaml")])
  return (service, launcher)
}

@Test @MainActor func addingFilesListsPlayersAndProblems() async {
  let (service, launcher) = await serviceWithPlayers([])
  #expect(launcher.calls == [["inspect", "/p/ash.yaml", "/p/misty.yaml", "/p/bad.yaml"]])
  #expect(service.players.map(\.name) == ["Ash", "Misty"])
  #expect(service.problems == ["bad.yaml isn't a player file Pallago can read."])
  #expect(service.phase == .collecting)
  await service.add([URL(fileURLWithPath: "/p/ash.yaml")])   // already added: no launch
  #expect(launcher.calls.count == 1)
  service.remove(service.players[0])
  #expect(service.players.map(\.name) == ["Misty"])
}

@Test @MainActor func websiteRouteGeneratesThenUploads() async throws {
  let (service, launcher) = await serviceWithPlayers([
    finished(#"{"event":"progress","message":"Creating the game…"}"#, generatedLine),
    finished(#"{"event":"progress","message":"Opening a room…"}"#,
             #"{"event":"room","url":"https://archipelago.gg/room/R1","address":"archipelago.gg:38281"}"#),
  ])
  await service.create(.website)
  try #require(launcher.calls.count == 3)
  #expect(launcher.calls[1].prefix(2) == ["generate", "--out"])
  #expect(launcher.calls[1][2].hasPrefix("/tmp/hosted/"))
  #expect(Array(launcher.calls[1].suffix(2)) == ["/p/ash.yaml", "/p/misty.yaml"])
  #expect(launcher.calls[2] == ["upload", "/tmp/hosted/g/AP_1.zip"])
  #expect(service.phase == .hosted(HostedGame(link: "https://archipelago.gg/room/R1", address: "archipelago.gg:38281",
                                              joinAddress: "archipelago.gg:38281", password: nil, onThisMac: false)))
}

@Test @MainActor func generationErrorNamesThePlayer() async {
  let (service, launcher) = await serviceWithPlayers([
    finished(#"{"event":"error","message":"Couldn't create the game: bad goal","player":"Misty"}"#),
  ])
  await service.create(.website)
  #expect(launcher.calls.count == 2)   // no upload after a failed generation
  #expect(service.phase == .failed("Couldn't create the game: bad goal", player: "Misty"))
}

@Test @MainActor func thisMacRouteServesAndStops() async throws {
  let server = FakeChannel()
  let (service, launcher) = await serviceWithPlayers([finished(generatedLine), server])
  let creating = Task { await service.create(.thisMac(password: "pw")) }
  server.push(#"{"event":"serving","port":38281,"addresses":["192.168.1.5"]}"#)
  await eventually { if case .hosted = service.phase { true } else { false } }
  try #require(launcher.calls.count == 3)
  #expect(launcher.calls[2] == ["serve", "/tmp/hosted/g/AP_1.zip", "--host", "0.0.0.0", "--port", "38281", "--password", "pw"])
  #expect(service.phase == .hosted(HostedGame(link: "192.168.1.5:38281", address: "192.168.1.5:38281",
                                              joinAddress: "127.0.0.1:38281", password: "pw", onThisMac: true)))
  service.stop()
  #expect(server.isStopped)
  server.finish()
  await creating.value
  #expect(service.phase == .collecting)   // the stream ending after stop() is not a crash
  #expect(service.players.count == 2)
}

@Test @MainActor func serverThatExitsIsReported() async {
  let server = FakeChannel()
  let (service, _) = await serviceWithPlayers([finished(generatedLine), server])
  let creating = Task { await service.create(.thisMac(password: "")) }
  server.push(#"{"event":"serving","port":5000,"addresses":[]}"#)
  await eventually { if case .hosted = service.phase { true } else { false } }
  if case .hosted(let game) = service.phase { #expect(game.link == "127.0.0.1:5000" && game.password == nil) }
  server.finish()
  await creating.value
  #expect(service.phase == .failed(HostService.Note.serverStopped, player: nil))
}

@Test @MainActor func serverThatNeverStartsTimesOut() async {
  let server = FakeChannel(), sleeper = ManualSleeper()
  let (service, _) = await serviceWithPlayers([finished(generatedLine), server], sleep: sleeper)
  let creating = Task { await service.create(.thisMac(password: "")) }
  await eventually { sleeper.pending == 1 }
  #expect(service.phase == .creating("Starting the game on this Mac…"))
  sleeper.fire()
  await eventually { if case .failed = service.phase { true } else { false } }
  #expect(service.phase == .failed(HostService.Note.slowStart, player: nil))
  #expect(server.isStopped)
  server.finish()
  await creating.value
  #expect(service.phase == .failed(HostService.Note.slowStart, player: nil))
}

@Test @MainActor func deadlineAfterStartingDoesNothing() async {
  let server = FakeChannel(), sleeper = ManualSleeper()
  let (service, _) = await serviceWithPlayers([finished(generatedLine), server], sleep: sleeper)
  let creating = Task { await service.create(.thisMac(password: "")) }
  server.push(#"{"event":"serving","port":5000,"addresses":["10.0.0.2"]}"#)
  await eventually { if case .hosted = service.phase { sleeper.pending == 1 } else { false } }
  sleeper.fire()
  try? await Task.sleep(for: .milliseconds(20))
  if case .hosted = service.phase {} else { Issue.record("deadline ended a running game: \(service.phase)") }
  #expect(!server.isStopped)
  service.stop()
  server.finish()
  await creating.value
}

@Test @MainActor func missingHelperSaysSo() async {
  let service = HostService(launch: { _ in nil }, workspace: workspace)
  await service.add([URL(fileURLWithPath: "/p/ash.yaml")])
  #expect(service.phase == .failed(HostService.Note.missingHelper, player: nil))
}

@Test func decodesEveryEvent() {
  #expect(decodeHostEvent(#"{"event":"progress","message":"x"}"#) == .progress("x"))
  #expect(decodeHostEvent(#"{"event":"error","message":"m","player":null}"#) == .error("m", player: nil))
  #expect(decodeHostEvent(#"{"event":"serving","port":1,"addresses":["a"]}"#) == .serving(port: 1, addresses: ["a"]))
  #expect(decodeHostEvent("not json") == nil)
  #expect(decodeHostEvent(#"{"event":"room","url":"u"}"#) == nil)
}

@Test func runningSwapsTheScript() {
  let base = HelperConfig(executable: URL(fileURLWithPath: "/py"), arguments: ["/res/helper/availability_helper.py"],
                          workingDirectory: URL(fileURLWithPath: "/"), environment: ["A": "1"])
  let host = base.running("host.py")
  #expect(host.arguments == ["/res/helper/host.py"])
  #expect(host.environment == ["A": "1"] && host.executable == base.executable)
}
