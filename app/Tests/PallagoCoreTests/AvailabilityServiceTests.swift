import Foundation
import Testing
@testable import PallagoCore

final class FakeChannel: HelperChannel, @unchecked Sendable {
  private let lock = NSLock()
  private var _sent: [String] = []
  private var _stopped = false
  let lines: AsyncStream<String>
  private let continuation: AsyncStream<String>.Continuation

  init() { (lines, continuation) = AsyncStream<String>.makeStream() }

  var failSends = false
  struct SendFailed: Error {}
  func send(_ line: String) throws {
    if failSends { throw SendFailed() }
    lock.withLock { _sent.append(line) }
  }
  func stop() { lock.withLock { _stopped = true } }
  func push(_ line: String) { continuation.yield(line) }
  func finish() { continuation.finish() }

  var isStopped: Bool { lock.withLock { _stopped } }
  var commands: [String] {
    lock.withLock { _sent }.compactMap {
      (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["cmd"] as? String
    }
  }
  var sent: [String] { lock.withLock { _sent } }
}

/// Hands out the given channels in order; counts launches.
@MainActor final class Launcher {
  var channels: [FakeChannel]
  private(set) var launches = 0
  init(_ channels: [FakeChannel]) { self.channels = channels }
  func launch() -> HelperChannel? {
    launches += 1
    return channels.isEmpty ? nil : channels.removeFirst()
  }
}

@MainActor private func eventually(_ cond: () -> Bool) async {
  for _ in 0..<200 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor private func connectedStore() -> SessionStore {
  let store = SessionStore()
  store.state = makeBase()
  return store
}

@Test @MainActor func startsHelperWithStartThenItems() {
  let fake = FakeChannel()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  #expect(fake.commands == ["start", "items"])
  #expect(fake.sent[0].contains("\"game\":\"Pokemon Emerald\""))
  #expect(store.state.availability == .working)
}

@Test @MainActor func availableReplyBecomesReady() async {
  let fake = FakeChannel()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  fake.push(#"{"event":"available","locations":[11]}"#)
  await eventually { store.state.availability == .ready([11]) }
  #expect(store.state.availability == .ready([11]))
}

@Test @MainActor func newItemsSendFullListOnce() {
  let fake = FakeChannel()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  store.state.items.append(ReceivedItem(id: 0, name: "Rare Candy", from: "Mara", network: NetworkItem(item: 5, location: 10, player: 2, flags: 0)))
  service.sessionChanged()
  service.sessionChanged()
  #expect(fake.commands == ["start", "items", "items"])
  #expect(fake.sent[2].contains("[[5,10,2,0]]"))
}

@Test @MainActor func missingHelperShowsNote() {
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: { nil })
  service.sessionChanged()
  service.sessionChanged()
  #expect(store.state.availability == .off(AvailabilityNote.missingHelper))
}

@Test @MainActor func sendFailureTurnsAvailabilityOffAndStopsChannel() {
  let fake = FakeChannel()
  fake.failSends = true
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  #expect(store.state.availability == .off(AvailabilityNote.failed))
  #expect(fake.isStopped)
}

@Test @MainActor func launchFailureShowsFailedNote() {
  struct Boom: Error {}
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: { throw Boom() })
  service.sessionChanged()
  #expect(store.state.availability == .off(AvailabilityNote.failed))
}

@Test @MainActor func helperExitTurnsAvailabilityOff() async {
  let fake = FakeChannel()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  fake.push(#"{"event":"available","locations":[11]}"#)
  await eventually { store.state.availability == .ready([11]) }
  fake.finish()
  await eventually { store.state.availability == .off(AvailabilityNote.failed) }
  #expect(store.state.availability == .off(AvailabilityNote.failed))
}

@Test @MainActor func lateReplyFromOldSessionIsIgnored() async {
  let first = FakeChannel(), second = FakeChannel()
  let store = connectedStore()
  let launcher = Launcher([first, second])
  let service = AvailabilityService(store: store, launch: launcher.launch)
  service.sessionChanged()
  store.state.slotData = .object(["x": .int(1)])
  service.sessionChanged()
  #expect(launcher.launches == 2)
  #expect(first.isStopped)
  first.push(#"{"event":"available","locations":[11]}"#)
  first.finish()
  try? await Task.sleep(for: .milliseconds(100))
  #expect(store.state.availability == .working)
  second.push(#"{"event":"available","locations":[12]}"#)
  await eventually { store.state.availability == .ready([12]) }
  #expect(store.state.availability == .ready([12]))
}

@Test @MainActor func reconnectToSameRoomKeepsHelper() {
  let fake = FakeChannel()
  let store = connectedStore()
  let launcher = Launcher([fake])
  let service = AvailabilityService(store: store, launch: launcher.launch)
  service.sessionChanged()
  store.state.status = .reconnecting
  service.sessionChanged()
  store.state.status = .connected
  service.sessionChanged()
  #expect(launcher.launches == 1)
  #expect(!fake.isStopped)
}

@Test @MainActor func stopEndsHelperQuietly() async {
  let fake = FakeChannel()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch)
  service.sessionChanged()
  service.stop()
  fake.finish()
  try? await Task.sleep(for: .milliseconds(100))
  #expect(fake.isStopped)
  #expect(store.state.availability == .off(""))
}

@Test func realProcessRoundTrip() async throws {
  let tmp = FileManager.default.temporaryDirectory
  let config = HelperConfig(
    executable: URL(fileURLWithPath: "/bin/sh"),
    arguments: ["-c", #"read l; echo '{"event":"available","locations":[3]}'; read l"#],
    workingDirectory: tmp, environment: [:])
  let channel = try HelperProcess.launch(config)
  try channel.send("hello")
  var iterator = channel.lines.makeAsyncIterator()
  let first = await iterator.next()
  #expect(first.flatMap(decodeHelperEvent) == .available([3]))
  channel.stop()
  let end = await iterator.next()
  #expect(end == nil)
}

@Test @MainActor func noReplyBeforeDeadlineTurnsAvailabilityOff() async {
  let fake = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  await eventually { sleeper.pending == 1 }
  sleeper.fire()
  await eventually { store.state.availability == .off(AvailabilityNote.failed) }
  #expect(store.state.availability == .off(AvailabilityNote.failed))
  #expect(fake.isStopped)
}

@Test @MainActor func replyBeforeDeadlineKeepsHelper() async {
  let fake = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  fake.push(#"{"event":"available","locations":[11]}"#)
  await eventually { store.state.availability == .ready([11]) }
  await eventually { sleeper.pending == 1 }
  sleeper.fire()
  await eventually { sleeper.pending == 0 }
  try? await Task.sleep(for: .milliseconds(50))
  #expect(store.state.availability == .ready([11]))
  #expect(!fake.isStopped)
}

@Test @MainActor func unavailableReplyDisarmsDeadline() async {
  let fake = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  fake.push(#"{"event":"unavailable","reason":"no_adapter"}"#)
  await eventually { store.state.availability == .off(AvailabilityNote.forReason("no_adapter")) }
  await eventually { sleeper.pending == 1 }
  sleeper.fire()
  await eventually { sleeper.pending == 0 }
  try? await Task.sleep(for: .milliseconds(50))
  #expect(store.state.availability == .off(AvailabilityNote.forReason("no_adapter")))
}

@Test @MainActor func itemsAfterUnavailableAreNotSentAndNoteSurvives() async {
  let fake = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  fake.push(#"{"event":"unavailable","reason":"no_adapter"}"#)
  await eventually { store.state.availability == .off(AvailabilityNote.forReason("no_adapter")) }
  store.state.items.append(ReceivedItem(id: 0, name: "Rare Candy", from: "Mara", network: NetworkItem(item: 5, location: 10, player: 2, flags: 0)))
  service.sessionChanged()
  sleeper.fire()
  try? await Task.sleep(for: .milliseconds(50))
  #expect(store.state.availability == .off(AvailabilityNote.forReason("no_adapter")))
  #expect(fake.commands == ["start", "items"])
}

@Test @MainActor func oldChannelDeadlineIgnoredAfterReconnect() async {
  let first = FakeChannel(), second = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([first, second]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  await eventually { sleeper.pending == 1 }   // the stale timer must register first
  store.state.slotData = .object(["x": .int(1)])
  service.sessionChanged()
  await eventually { sleeper.pending == 2 }
  sleeper.fireFirst()   // the stale timer; the second channel is still awaiting with no reply
  await eventually { sleeper.pending == 1 }
  try? await Task.sleep(for: .milliseconds(50))
  #expect(!second.isStopped)
  #expect(store.state.availability == .working)
}

@Test @MainActor func secondOutstandingRequestStillHasDeadline() async {
  let fake = FakeChannel(), sleeper = ManualSleeper()
  let store = connectedStore()
  let service = AvailabilityService(store: store, launch: Launcher([fake]).launch, sleep: sleeper.sleep)
  service.sessionChanged()
  store.state.items.append(ReceivedItem(id: 0, name: "Rare Candy", from: "Mara", network: NetworkItem(item: 5, location: 10, player: 2, flags: 0)))
  service.sessionChanged()
  #expect(fake.commands == ["start", "items", "items"])
  fake.push(#"{"event":"available","locations":[11]}"#)
  await eventually { store.state.availability == .ready([11]) }
  await eventually { sleeper.pending == 3 }
  sleeper.fire()
  await eventually { store.state.availability == .off(AvailabilityNote.failed) }
  #expect(store.state.availability == .off(AvailabilityNote.failed))
  #expect(fake.isStopped)
}
