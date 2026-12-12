import Foundation
import Testing
@testable import PallagoCore

/// Recorded by hand on 2026-12-12 from https://archipelago.gg/api/room_status/C-aK65llSou1nJY0ARN9Jw.
private let recordedStatus = #"""
{"downloads":[{"download":"/dl_patch/C-aK65llSou1nJY0ARN9Jw/138719","slot":2},{"download":"/dl_patch/C-aK65llSou1nJY0ARN9Jw/138720","slot":1}],"last_activity":"Fri, 11 Dec 2026 15:41:36 GMT","last_port":56641,"players":[["Player1","Super Metroid"],["Player2","Super Metroid"]],"timeout":7200,"tracker":"31F5wc_qR4iIATM5dKybNw"}
"""#

private let link = RoomLink(page: URL(string: "https://archipelago.gg/room/C-aK65llSou1nJY0ARN9Jw")!, host: "archipelago.gg", id: "C-aK65llSou1nJY0ARN9Jw")

/// Answers each URL from a table; records what was asked.
private final class FakeWeb: @unchecked Sendable {
  private let lock = NSLock()
  private var _asked: [URL] = []
  let answers: [String: Result<(Int, String), URLError>]
  init(_ answers: [String: Result<(Int, String), URLError>]) { self.answers = answers }
  var asked: [URL] { lock.withLock { _asked } }

  func fetch(_ url: URL) async throws -> (Data, URLResponse) {
    lock.withLock { _asked.append(url) }
    let (code, body) = try (answers[url.absoluteString] ?? .success((404, ""))).get()
    return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
  }
}

private let page = "https://archipelago.gg/room/C-aK65llSou1nJY0ARN9Jw"
private let api = "https://archipelago.gg/api/room_status/C-aK65llSou1nJY0ARN9Jw"

@Test func parsesRoomLinks() {
  for text in [page, " \(page)/ ", "archipelago.gg/room/C-aK65llSou1nJY0ARN9Jw", "\(page)?x=1"] {
    guard case .link(let l) = parseJoinTarget(text) else { Issue.record("not a link: \(text)"); continue }
    #expect(l.host == "archipelago.gg")
    #expect(l.id == "C-aK65llSou1nJY0ARN9Jw")
    #expect(l.statusURL.absoluteString == api)
    #expect(l.canonical == page)   // one Recent entry however the link was typed
  }
}

@Test func parsesAddresses() {
  #expect(parseJoinTarget("archipelago.gg:38281") == .address("archipelago.gg:38281"))
  #expect(parseJoinTarget("/connect archipelago.gg:56641") == .address("archipelago.gg:56641"))
  #expect(parseJoinTarget("127.0.0.1:38281") == .address("127.0.0.1:38281"))
  #expect(parseJoinTarget("192.168.1.20:38281") == .address("192.168.1.20:38281"))
  #expect(parseJoinTarget("my-mac.local:38281") == .address("my-mac.local:38281"))
}

@Test func rejectsNonRooms() {
  #expect(parseJoinTarget("") == nil)
  #expect(parseJoinTarget("https://archipelago.gg/seed/abc") == nil)
  #expect(parseJoinTarget("https://archipelago.gg/room/") == nil)
}

@Test func decodesRecordedStatus() throws {
  let status = try JSONDecoder().decode(RoomStatus.self, from: Data(recordedStatus.utf8))
  #expect(status.port == 56641)
  #expect(status.players == [.init(name: "Player1", game: "Super Metroid"), .init(name: "Player2", game: "Super Metroid")])
}

@Test func fetchRoomWakesThenReadsStatus() async throws {
  let web = FakeWeb([page: .success((200, "<html>")), api: .success((200, recordedStatus))])
  let room = try await fetchRoom(link, fetch: web.fetch)
  #expect(room.address == "archipelago.gg:56641")
  #expect(room.players.map(\.name) == ["Player1", "Player2"])
  #expect(web.asked.map(\.absoluteString) == [page, api])
}

@Test func fetchRoomErrors() async {
  let notStarted = recordedStatus.replacingOccurrences(of: "56641", with: "0")
  let failed = recordedStatus.replacingOccurrences(of: "56641", with: "-1")
  let cases: [([String: Result<(Int, String), URLError>], JoinError)] = [
    ([:], .notFound),
    ([page: .failure(URLError(.notConnectedToInternet))], .offline),
    ([page: .success((200, "")), api: .success((200, notStarted))], .starting),
    ([page: .success((200, "")), api: .success((200, failed))], .failedToStart),
    ([page: .success((200, "")), api: .success((200, "<html>"))], .unexpected),
    ([page: .success((200, "")), api: .success((500, ""))], .unexpected),
  ]
  for (answers, expected) in cases {
    do throws(JoinError) {
      _ = try await fetchRoom(link, fetch: FakeWeb(answers).fetch)
      Issue.record("expected \(expected)")
    } catch {
      #expect(error == expected)
    }
  }
}

@Test func patchFiles() {
  #expect(isPatchFile(URL(fileURLWithPath: "/tmp/AP_1_P1_Bridge.apemerald")))
  #expect(isPatchFile(URL(fileURLWithPath: "/tmp/x.APLTTP")))
  #expect(!isPatchFile(URL(fileURLWithPath: "/tmp/pokemon_emerald.apworld")))
  #expect(!isPatchFile(URL(fileURLWithPath: "/tmp/notes.txt")))
  #expect(!isPatchFile(URL(fileURLWithPath: "/Applications/Safari.app")))
  #expect(!isPatchFile(URL(fileURLWithPath: "/tmp/game.apk")))
  #expect(isPatchFile(URL(fileURLWithPath: "/tmp/x.apsm")))
  #expect(!isPatchFile(URL(string: "https://example.com/x.apemerald")!))
}

@Test func rememberPutsNewestFirstWithoutDuplicates() {
  let a = RecentRoom(target: "a:1", name: "Bridge", game: "Pokemon Emerald")
  let b = RecentRoom(target: "b:1", name: "Mara", game: "Other")
  var list = remember(a, in: [])
  list = remember(b, in: list)
  list = remember(a, in: list)
  #expect(list == [a, b])
  #expect(remember(a, in: (0..<9).map { RecentRoom(target: "\($0)", name: "n", game: "g") }, limit: 5).count == 5)
}
