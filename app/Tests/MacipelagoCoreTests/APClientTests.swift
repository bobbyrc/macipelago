import Foundation
import Testing
@testable import MacipelagoCore

private let roomInfo = #"[{"cmd":"RoomInfo","seed_name":"S","password":false,"games":["Pokemon Emerald"]}]"#
private let dataPackage = #"[{"cmd":"DataPackage","data":{"games":{"Pokemon Emerald":{"item_name_to_id":{"Rare Candy":5},"location_name_to_id":{"A":10,"B":11,"C":12}}}}}]"#
private let connected = #"[{"cmd":"Connected","team":0,"slot":1,"players":[{"team":0,"slot":1,"alias":"Bridge","name":"Bridge"}],"missing_locations":[11,12],"checked_locations":[10],"slot_info":{"1":{"game":"Pokemon Emerald"}}}]"#
private let refused = #"[{"cmd":"ConnectionRefused","errors":["InvalidSlot"]}]"#
private let itemGap = #"[{"cmd":"ReceivedItems","index":5,"items":[{"item":5,"location":10,"player":1,"flags":0}]}]"#
private let handshake = [roomInfo, dataPackage, connected]

/// Hands out scripted frames, then either throws (`closes`) or suspends until close() is called.
private final class FakeTransport: Transport, @unchecked Sendable {
  private let lock = NSLock()
  private var queue: [String]
  private let closes: Bool
  private var ended = false
  private var waiter: CheckedContinuation<String, Error>?
  private var _sent: [String] = []
  private var _closed = false

  struct Closed: Error {}

  init(_ frames: [String], closes: Bool) { queue = frames; self.closes = closes }

  var sentCommands: [String] {
    lock.withLock { _sent }.compactMap {
      (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]])?.first?["cmd"] as? String
    }
  }

  var isClosed: Bool { lock.withLock { _closed } }

  func send(_ text: String) async throws { lock.withLock { _sent.append(text) } }

  func receive() async throws -> String {
    try await withCheckedThrowingContinuation { c in
      lock.lock(); defer { lock.unlock() }
      if !queue.isEmpty { c.resume(returning: queue.removeFirst()) }
      else if ended || closes { c.resume(throwing: Closed()) }
      else { waiter = c }
    }
  }

  func close() {
    lock.lock(); defer { lock.unlock() }
    ended = true; _closed = true
    waiter?.resume(throwing: Closed()); waiter = nil
  }
}

/// Records what the client asked for and hands out the given transports in order.
private final class Harness: @unchecked Sendable {
  private let lock = NSLock()
  private var pending: [FakeTransport]
  private var _urls: [URL] = []
  private var _handedOut: [FakeTransport] = []
  private var _statusesAtSleep: [ConnectionStatus] = []
  private var _doneAtSleep: [Int] = []
  private var _delays: [Duration] = []
  let failing: Set<String>

  init(_ transports: [FakeTransport], failing: Set<String> = []) { pending = transports; self.failing = failing }

  var urls: [URL] { lock.withLock { _urls } }
  var handedOut: [FakeTransport] { lock.withLock { _handedOut } }
  var statusesAtSleep: [ConnectionStatus] { lock.withLock { _statusesAtSleep } }
  var doneAtSleep: [Int] { lock.withLock { _doneAtSleep } }
  var delays: [Duration] { lock.withLock { _delays } }
  func recordSleep(_ s: ConnectionStatus, done: Int, _ d: Duration) {
    lock.withLock { _statusesAtSleep.append(s); _doneAtSleep.append(done); _delays.append(d) }
  }

  func open(_ url: URL) throws -> Transport {
    try lock.withLock {
      _urls.append(url)
      if failing.contains(url.scheme ?? "") { throw FakeTransport.Closed() }
      let t = pending.removeFirst()
      _handedOut.append(t)
      return t
    }
  }

  @MainActor func client(_ store: SessionStore) -> APClient {
    APClient(
      store: store,
      connectTransport: { try self.open($0) },
      sleep: { d in
        let (s, d2) = await MainActor.run { (store.state.status, store.state.doneCount) }
        self.recordSleep(s, done: d2, d)
      })
  }
}

@MainActor private func waitUntil(_ cond: () -> Bool) async {
  for _ in 0..<20_000 where !cond() { await Task.yield() }
}

@Test func normalizesAddresses() {
  #expect(normalizeAddress(" archipelago.gg:38281 ").map(\.absoluteString) == ["wss://archipelago.gg:38281", "ws://archipelago.gg:38281"])
  #expect(normalizeAddress("localhost").map(\.absoluteString) == ["ws://localhost:38281", "wss://localhost:38281"])
  #expect(normalizeAddress("ws://10.0.0.2:1234").map(\.absoluteString) == ["ws://10.0.0.2:1234"])
  #expect(normalizeAddress("").isEmpty)
}

@Test @MainActor func handshakeSendsPacketsInOrderAndFillsState() async {
  let fake = FakeTransport(handshake, closes: false)
  let h = Harness([fake])
  let store = SessionStore()
  let client = h.client(store)
  let task = Task { await client.connect(address: " localhost:38281 ", slotName: "Bridge", password: nil) }
  await waitUntil { store.state.status == .connected }
  client.disconnect()
  await task.value
  #expect(store.state.room == "localhost:38281")
  #expect(fake.sentCommands == ["GetDataPackage", "Connect"])
  #expect(store.state.totalCount == 3)
  #expect(store.state.status == .idle)
}

@Test @MainActor func refusalSetsMessageAndDoesNotRetry() async {
  let fake = FakeTransport([roomInfo, dataPackage, refused], closes: false)
  let h = Harness([fake])
  let store = SessionStore()
  await h.client(store).connect(address: "ws://x:1", slotName: "Nope", password: nil)
  #expect(store.state.status == .refused("No player with that name is in this room."))
  #expect(h.urls.count == 1)
  #expect(h.statusesAtSleep.isEmpty)
}

@Test @MainActor func dropAfterConnectedKeepsStateAndReconnects() async {
  let first = FakeTransport(handshake, closes: true)
  let second = FakeTransport(handshake, closes: false)
  let h = Harness([first, second])
  let store = SessionStore()
  let client = h.client(store)
  let task = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { h.handedOut.count == 2 && second.sentCommands == ["GetDataPackage", "Connect"] }
  client.disconnect()
  await task.value
  #expect(h.statusesAtSleep == [.reconnecting])
  #expect(h.doneAtSleep == [1])
  #expect(h.handedOut.count == 2)
}

@Test @MainActor func itemGapSendsSync() async {
  let fake = FakeTransport(handshake + [itemGap], closes: false)
  let h = Harness([fake])
  let store = SessionStore()
  let client = h.client(store)
  let task = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { fake.sentCommands.contains("Sync") }
  client.disconnect()
  await task.value
  #expect(fake.sentCommands == ["GetDataPackage", "Connect", "Sync"])
  #expect(store.state.needsSync == false)
}

@Test @MainActor func fallsBackToSecondURLWhenFirstFailsToOpen() async {
  let fake = FakeTransport([roomInfo, dataPackage, refused], closes: false)
  let h = Harness([fake], failing: ["wss"])
  let store = SessionStore()
  await h.client(store).connect(address: "archipelago.gg:38281", slotName: "Bridge", password: nil)
  #expect(h.urls.map(\.absoluteString) == ["wss://archipelago.gg:38281", "ws://archipelago.gg:38281"])
  #expect(h.handedOut.count == 1)
}

@Test @MainActor func disconnectThenConnectLeavesOneLiveSession() async {
  let a = FakeTransport(handshake, closes: false)
  let b = FakeTransport(handshake, closes: false)
  let h = Harness([a, b])
  let store = SessionStore()
  let client = h.client(store)
  let t1 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { store.state.status == .connected }
  client.disconnect()
  let t2 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { b.sentCommands == ["GetDataPackage", "Connect"] && store.state.status == .connected }
  await t1.value
  #expect(a.isClosed)
  #expect(h.handedOut.count == 2)
  #expect(h.delays.isEmpty)
  #expect(store.state.status == .connected)
  client.disconnect()
  await t2.value
}

@Test @MainActor func secondConnectReplacesFirst() async {
  let a = FakeTransport(handshake, closes: false)
  let b = FakeTransport(handshake, closes: false)
  let h = Harness([a, b])
  let store = SessionStore()
  let client = h.client(store)
  let t1 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { store.state.status == .connected }
  let t2 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await t1.value
  await waitUntil { b.sentCommands == ["GetDataPackage", "Connect"] && store.state.status == .connected }
  #expect(a.isClosed)
  #expect(h.handedOut.count == 2)
  #expect(h.delays.isEmpty)
  #expect(store.state.status == .connected)
  client.disconnect()
  await t2.value
}

@Test @MainActor func backoffFollowsOneTwoFourEightFifteenAndResets() async {
  let last = FakeTransport(handshake, closes: false)
  let empties = (0..<5).map { _ in FakeTransport([], closes: true) }
  let h = Harness([FakeTransport(handshake, closes: true)] + empties + [FakeTransport(handshake, closes: true), last])
  let store = SessionStore()
  let client = h.client(store)
  let task = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { h.handedOut.count == 8 && last.sentCommands == ["GetDataPackage", "Connect"] }
  client.disconnect()
  await task.value
  #expect(h.delays == [1, 2, 4, 8, 15, 15, 1].map { Duration.seconds($0) })
}

@Test @MainActor func newConnectClearsPreviousRoomState() async {
  let itemSend = #"[{"cmd":"PrintJSON","type":"ItemSend","data":[],"receiving":1,"item":{"item":5,"location":10,"player":1,"flags":0}}]"#
  let a = FakeTransport(handshake + [itemSend], closes: false)
  let b = FakeTransport(handshake, closes: false)
  let h = Harness([a, b])
  let store = SessionStore()
  let client = h.client(store)
  let t1 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { store.state.activity.count == 1 }
  #expect(store.state.activity.count == 1)
  client.disconnect()
  await t1.value
  let t2 = Task { await client.connect(address: "ws://y:1", slotName: "Bridge", password: nil) }
  await waitUntil { b.sentCommands == ["GetDataPackage", "Connect"] && store.state.status == .connected }
  #expect(store.state.activity.isEmpty)
  #expect(store.state.status == .connected)
  #expect(store.state.totalCount == 3)
  client.disconnect()
  await t2.value
}

@Test @MainActor func serviceSeesConnectedSession() async {
  let fake = FakeTransport(handshake, closes: false)
  let h = Harness([fake])
  let store = SessionStore()
  let channel = FakeChannel()
  let launcher = Launcher([channel])
  let service = AvailabilityService(store: store, launch: launcher.launch)
  let client = APClient(store: store, connectTransport: { try h.open($0) }, availability: service)
  let task = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { channel.commands == ["start", "items"] }
  client.disconnect()
  await task.value
  #expect(launcher.launches == 1)
  #expect(channel.sent[0].contains("\"game\":\"Pokemon Emerald\""))
  #expect(channel.isStopped)
}

@Test @MainActor func connectAgainRestartsHelper() async {
  let a = FakeTransport(handshake, closes: false)
  let b = FakeTransport(handshake, closes: false)
  let h = Harness([a, b])
  let store = SessionStore()
  let first = FakeChannel(), second = FakeChannel()
  let launcher = Launcher([first, second])
  let service = AvailabilityService(store: store, launch: launcher.launch)
  let client = APClient(store: store, connectTransport: { try h.open($0) }, availability: service)
  let t1 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { first.commands == ["start", "items"] }
  let t2 = Task { await client.connect(address: "ws://x:1", slotName: "Bridge", password: nil) }
  await waitUntil { second.commands == ["start", "items"] }
  #expect(first.isStopped)
  #expect(launcher.launches == 2)
  client.disconnect()
  await t1.value
  await t2.value
}
