import AppKit
import Foundation
import PallagoCore
import SwiftUI

@main
enum Main {
  @MainActor
  static func main() {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--probe" {
      Task { await runProbe(Array(args.dropFirst())) }
      dispatchMain()
    }
    PallagoApp.main()
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct PallagoApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  private let store = SessionStore()
  private let client: APClient

  init() {
    // Without an app bundle (`swift run`) the process is not a regular app and shows no window.
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.activate(ignoringOtherApps: true)
    let client = APClient(store: store, availability: makeAvailabilityService(store))
    self.client = client
    // Stops the helper on quit; relying on its stdin EOF alone would leave a hung helper running.
    NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated { client.disconnect() }
    }
    if CommandLine.arguments.contains("--demo") { store.state = SampleData.emerald }
  }

  /// `--appearance light|dark` forces a scheme (for screenshots); anything else follows the system.
  private var forcedScheme: ColorScheme? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--appearance"), i + 1 < args.count else { return nil }
    switch args[i + 1] {
    case "light": return .light
    case "dark": return .dark
    default: return nil
    }
  }

  var body: some Scene {
    WindowGroup {
      RootView(store: store, client: client)
        .preferredColorScheme(forcedScheme)
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])  // a patch opened from Finder goes to this window
    }
    .windowStyle(.hiddenTitleBar)
    .handlesExternalEvents(matching: ["*"])
  }
}

/// A screen opened from Home. Each one calls its `onDone` to come back.
enum Destination: Equatable {
  case join(RecentRoom?), playerFile, host, play(URL)
}

struct RootView: View {
  let store: SessionStore
  let client: APClient
  @State private var destination: Destination?
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    let state = store.state  // read once; children get plain values
    let regions = state.regions  // computed once; children get plain values
    let done = state.doneCount
    let total = state.totalCount
    let showRoom = state.status == .connected || state.status == .reconnecting
    VStack(spacing: 0) {
      Text(showRoom && !state.room.isEmpty ? state.room : "Pallago")
        .font(.system(size: 12)).foregroundStyle(c(.muted))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 78)  // clears the window buttons
        .frame(height: 38)
        .background(c(.titleBar))
      c(.separator).frame(height: 1)
      // An open destination first; otherwise the tracker while in a room, and Home the rest of the time.
      if let destination {
        let back = { self.destination = nil }
        switch destination {
        case .join(let resume): JoinView(store: store, client: client, resume: resume, onDone: back)
        case .playerFile: PlayerFileView(onDone: back)
        case .host: HostView(client: client, onDone: back)
        case .play(let patch): PlayView(patch: patch, client: client, onDone: back)
        }
      } else if showRoom {
        HStack(spacing: 0) {
          SidebarView(game: state.game, slotName: state.slotName, status: state.status, done: done, total: total, disconnect: { client.disconnect() })
          c(.separator).frame(width: 1)
          TrackerView(regions: regions, done: done, total: total, availability: state.availability)
          c(.separator).frame(width: 1)
          ActivityView(activity: state.activity)
        }
      } else {
        HomeView(
          onPatch: { destination = .play($0) },
          onJoin: { destination = .join($0) },
          onPlayerFile: { destination = .playerFile },
          onHost: { destination = .host })
      }
    }
    .background(c(.window))
    .tint(c(.accent))
    .frame(minWidth: 860, minHeight: 560)
    .ignoresSafeArea()
    .onOpenURL { url in if isPatchFile(url) { destination = .play(url) } }
  }
}

/// Connects to a room, prints one summary line, and exits. Used to check the client against a real server.
@MainActor
func runProbe(_ args: [String]) async -> Never {
  guard args.count >= 2 else {
    writeError("usage: Pallago --probe <address> <slot> [password]")
    exit(64)
  }
  let address = args[0]
  let store = SessionStore()
  let client = APClient(store: store, availability: makeAvailabilityService(store))
  Task { await client.connect(address: address, slotName: args[1], password: args.count > 2 ? args[2] : nil) }

  let deadline = ContinuousClock.now + .seconds(15)
  while ContinuousClock.now < deadline {
    switch store.state.status {
    case .connected:
      try? await Task.sleep(for: .milliseconds(500))   // lets the server's initial ReceivedItems packet land
      let settled = ContinuousClock.now + .seconds(60)
      while ContinuousClock.now < settled {
        switch store.state.availability {
        case .ready: break
        case .off(let note) where !note.isEmpty: break
        default:
          try? await Task.sleep(for: .milliseconds(100))
          continue
        }
        break
      }
      let s = store.state
      let head = "\(s.game) · \(s.slotName): \(s.doneCount) of \(s.totalCount) checks, \(s.items.count) items"
      switch s.availability {
      case .ready(let ids): print("\(head), \(ids.count) available")
      case .off(let note): print("\(head), availability off: \(note)")
      case .working: print("\(head), availability still working after 60 s")
      }
      client.disconnect()
      exit(0)
    case .refused(let message):
      writeError(message)
      exit(1)
    default:
      try? await Task.sleep(for: .milliseconds(100))
    }
  }
  writeError("Timed out connecting to \(address)")
  exit(2)
}

@MainActor
private func makeAvailabilityService(_ store: SessionStore) -> AvailabilityService {
  AvailabilityService(store: store, launch: {
    let userDirectory = archipelagoUserDirectory()
    guard let resources = Bundle.main.resourceURL,
          let bundled = HelperConfig.bundled(resources: resources, userDirectory: userDirectory) else {
      // Inside an .app a missing bundled helper means a broken bundle: show the missing-helper note, not the dev checkout.
      guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
      return try HelperConfig.development().map(HelperProcess.launch)
    }
    try FileManager.default.createDirectory(at: userDirectory, withIntermediateDirectories: true)
    return try HelperProcess.launch(bundled)
  })
}

private func archipelagoUserDirectory() -> URL {
  FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Pallago/Archipelago")
}

private func writeError(_ text: String) {
  FileHandle.standardError.write(Data((text + "\n").utf8))
}
