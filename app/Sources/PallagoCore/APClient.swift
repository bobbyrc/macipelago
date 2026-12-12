import Foundation
import Observation

public protocol Transport: Sendable {            // one WebSocket connection
  func send(_ text: String) async throws
  func receive() async throws -> String          // throws when the socket closes
  func close()
}

@MainActor @Observable public final class SessionStore {
  public var state = SessionState()
  public init() {}
}

/// "host:port" -> [wss, ws]; localhost/127.0.0.1 -> [ws, wss]; an explicit ws:// or wss:// is kept alone.
public func normalizeAddress(_ input: String) -> [URL] {
  let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
  if text.isEmpty { return [] }
  let lower = text.lowercased()
  if lower.hasPrefix("ws://") || lower.hasPrefix("wss://") { return URL(string: text).map { [$0] } ?? [] }
  guard let parts = URLComponents(string: "ws://" + text), let host = parts.host, !host.isEmpty else { return [] }
  let port = parts.port ?? 38281
  let schemes = (host == "localhost" || host == "127.0.0.1") ? ["ws", "wss"] : ["wss", "ws"]
  return schemes.compactMap { URL(string: "\($0)://\(host):\(port)") }
}

@MainActor public final class APClient {
  private static let unreachable = "Couldn't reach that room. Check the address and try again."
  private static let retryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(15)]

  private enum End { case refused, dropped, stopped }

  private let store: SessionStore
  public var status: ConnectionStatus { store.state.status }
  private let connectTransport: @Sendable (URL) async throws -> Transport
  private let sleep: @Sendable (Duration) async -> Void
  private var current: Transport?
  private var sleeping: Task<Void, Never>?
  private let availability: AvailabilityService?
  private var generation = 0   // bumped by connect/disconnect; a loop whose number is stale must exit silently

  public init(
    store: SessionStore,
    connectTransport: @escaping @Sendable (URL) async throws -> Transport = URLSessionTransport.connect,
    sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
    availability: AvailabilityService? = nil
  ) {
    self.availability = availability
    self.store = store
    self.connectTransport = connectTransport
    self.sleep = sleep
  }

  /// Returns when the session ends: refused, unreachable on the first attempt, or disconnect() / a newer connect() called.
  public func connect(address: String, slotName: String, password: String?) async {
    generation += 1
    let mine = generation
    current?.close(); current = nil
    sleeping?.cancel(); sleeping = nil
    availability?.stop()
    store.state = SessionState()   // a user-initiated connect starts clean; the reconnect loop below never resets
    store.state.room = address.trimmingCharacters(in: .whitespacesAndNewlines)
    store.state.status = .connecting
    let urls = normalizeAddress(address)
    var workingURL: URL?
    var everConnected = false
    var failures = 0

    while mine == generation {
      var first: (Transport, String)?
      for url in workingURL.map({ [$0] }) ?? urls {
        let opened = try? await connectTransport(url)
        guard mine == generation else { opened?.close(); return }
        guard let transport = opened else { continue }
        current = transport
        let text = try? await transport.receive()
        guard mine == generation else { transport.close(); return }
        if let text { first = (transport, text); workingURL = url; break }
        transport.close()
      }

      if let (transport, text) = first {
        let end = await run(transport, firstFrame: text, slotName: slotName, password: password, mine: mine) {
          everConnected = true
          failures = 0
        }
        transport.close()
        guard mine == generation else { return }
        current = nil
        if end != .dropped { return }
      }

      guard everConnected else {
        store.state.status = .refused(Self.unreachable)
        return
      }
      store.state.status = .reconnecting
      let delay = Self.retryDelays[min(failures, Self.retryDelays.count - 1)]
      failures += 1
      let nap = Task { await sleep(delay) }
      sleeping = nap
      await nap.value
      guard mine == generation else { return }
      sleeping = nil
    }
  }

  public func disconnect() {
    generation += 1
    current?.close(); current = nil
    sleeping?.cancel(); sleeping = nil
    availability?.stop()
    store.state.status = .idle
  }

  private func run(
    _ transport: Transport, firstFrame: String, slotName: String, password: String?, mine: Int,
    onConnected: () -> Void
  ) async -> End {
    var text = firstFrame
    do {
      while true {
        // A frame that fails to decode is skipped; it must not drop the connection.
        for packet in (try? decodePackets(text)) ?? [] {
          guard mine == generation else { return .stopped }
          apply(packet, to: &store.state, now: Date())
          switch packet {
          case .roomInfo(_, _, let games): try await send(.getDataPackage(games: games), on: transport)
          case .dataPackage: try await send(.connect(name: slotName, password: password, uuid: Self.clientUUID), on: transport)
          case .connected: onConnected()
          case .connectionRefused: availability?.stop(); return .refused
          default: break
          }
        }
        guard mine == generation else { return .stopped }
        availability?.sessionChanged()
        if store.state.needsSync {
          store.state.needsSync = false
          try await send(.sync, on: transport)
        }
        text = try await transport.receive()
        guard mine == generation else { return .stopped }
      }
    } catch {
      return mine == generation ? .dropped : .stopped
    }
  }

  private func send(_ packet: ClientPacket, on transport: Transport) async throws {
    try await transport.send(try encodePackets([packet]))
  }

  private static var clientUUID: String {
    let key = "clientUUID"
    if let saved = UserDefaults.standard.string(forKey: key) { return saved }
    let fresh = UUID().uuidString
    UserDefaults.standard.set(fresh, forKey: key)
    return fresh
  }
}

public struct URLSessionTransport: Transport {
  private let task: URLSessionWebSocketTask

  public static func connect(_ url: URL) async throws -> Transport {
    let task = URLSession.shared.webSocketTask(with: url)
    task.maximumMessageSize = 64 * 1024 * 1024   // a full DataPackage exceeds the 1 MiB default
    task.resume()
    return URLSessionTransport(task: task)
  }

  public func send(_ text: String) async throws { try await task.send(.string(text)) }

  public func receive() async throws -> String {
    switch try await task.receive() {
    case .string(let text): return text
    case .data(let data): return String(decoding: data, as: UTF8.self)
    @unknown default: return ""
    }
  }

  public func close() { task.cancel(with: .goingAway, reason: nil) }
}
