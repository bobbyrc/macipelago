import AppKit
import PallagoCore
import SwiftUI
import UniformTypeIdentifiers

/// Host a game: collect everyone's player files, create the game on archipelago.gg or this Mac, share the link.
struct HostView: View {
  let client: APClient
  let onDone: () -> Void
  // One for the app: a game hosted on this Mac keeps running when the player goes back Home.
  @State private var host = HostView.shared
  @State private var onThisMac = false
  @State private var password = ""
  @State private var choosing = false
  @State private var me = ""
  @State private var joining = false
  @State private var copied = false
  @Environment(\.colorScheme) private var scheme

  init(client: APClient, onDone: @escaping () -> Void) {
    self.client = client
    self.onDone = onDone
  }

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    ScrollView { card.padding(.vertical, 24).frame(maxWidth: .infinity) }
      .fileImporter(isPresented: $choosing, allowedContentTypes: playerFileTypes, allowsMultipleSelection: true) { result in
        if case .success(let urls) = result { Task { await host.add(urls) } }
      }
      .onChange(of: client.status) { _, status in
        guard joining else { return }
        switch status {
        case .connected: joining = false; onDone()
        case .refused, .idle: joining = false
        default: break
        }
      }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 16) {
      Button(action: onDone) {
        Label("Home", systemImage: "chevron.left").font(.system(size: 12)).foregroundStyle(c(.muted))
      }
      .buttonStyle(.plain)
      switch host.phase {
      case .hosted(let game): hosted(game)
      case .creating(let message): creating(message)
      default: collecting
      }
    }
    .padding(24)
    .frame(width: 480)
    .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
  }

  // MARK: collecting player files

  private var collecting: some View {
    VStack(alignment: .leading, spacing: 14) {
      header("Host a game", "Ask each friend for their player file, add them all here, then create the game.")
      dropZone
      if !host.players.isEmpty { playerList }
      ForEach(host.problems, id: \.self) { note($0, .hint) }
      if !host.players.isEmpty { whereToHost }
      if case .failed(let message, _) = host.phase { note(message, .hint) }
      primaryButton("Create game", enabled: !host.players.isEmpty && !host.busy) {
        Task { await host.create(onThisMac ? .thisMac(password: password) : .website) }
      }
    }
  }

  private var dropZone: some View {
    VStack(spacing: 6) {
      if host.phase == .reading {
        ProgressView().controlSize(.small)
        Text("Reading files…").font(.system(size: 12)).foregroundStyle(c(.muted))
      } else {
        Image(systemName: "arrow.down.doc").font(.system(size: 20)).foregroundStyle(c(.accentText))
          .accessibilityHidden(true)
        Text("Drop player files here").font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
        Text("Each friend makes one for their game. Its name ends in .yaml.")
          .font(.system(size: 12)).foregroundStyle(c(.muted))
        Button("Choose files…") { choosing = true }
          .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(c(.accentText))
      }
    }
    .frame(maxWidth: .infinity).padding(.vertical, 18)
    .background(c(.accent).opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(c(.accent).opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    .dropDestination(for: URL.self) { urls, _ in
      Task { await host.add(urls.filter(\.isFileURL)) }
      return true
    }
  }

  private var playerList: some View {
    let failed: String? = if case .failed(_, let player) = host.phase { player } else { nil }
    return VStack(spacing: 0) {
      ForEach(Array(host.players.enumerated()), id: \.element.id) { i, player in
        if i > 0 { c(.separator).frame(height: 1) }
        HStack(spacing: 10) {
          tile(30)
          VStack(alignment: .leading, spacing: 1) {
            Text(player.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
            Text(player.game).font(.system(size: 11)).foregroundStyle(c(.muted))
          }
          Spacer()
          if player.name == failed { Pill(text: "Needs a fix", style: .hint) }
          Button { host.remove(player) } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(c(.muted))
          }
          .buttonStyle(.plain)
          .disabled(host.busy)
          .accessibilityLabel("Remove \(player.name)")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
      }
    }
    .background(c(.window), in: RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(c(.separator)))
  }

  private var whereToHost: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Where should the game run?").font(.system(size: 11)).foregroundStyle(c(.muted))
      choice(selected: !onThisMac, "On archipelago.gg",
             "Recommended. Friends join from anywhere with the link. Needs an internet connection.") { onThisMac = false }
      choice(selected: onThisMac, "On this Mac",
             "Friends on your Wi-Fi can join. Friends elsewhere need your router to let them in "
               + "(port forwarding, port 38281). Stops when you quit Pallago.") { onThisMac = true }
      if onThisMac {
        TextField("Password for friends (optional)", text: $password)
          .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.text))
          .padding(.horizontal, 10).padding(.vertical, 7)
          .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
          .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
          .accessibilityLabel("Password for friends, optional")
      }
    }
  }

  private func choice(selected: Bool, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .foregroundStyle(c(selected ? .accentText : .muted)).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
          Text(detail).font(.system(size: 11)).foregroundStyle(c(.muted)).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .padding(10)
      .background(c(selected ? .accent : .window).opacity(selected ? 0.08 : 1), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? c(.accent).opacity(0.6) : c(.separator)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  // MARK: creating

  private func creating(_ message: String) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      header("Creating your game", "This usually takes a few seconds.")
      HStack(spacing: 10) {
        ProgressView().controlSize(.small)
        Text(message).font(.system(size: 13)).foregroundStyle(c(.text))
      }
      Button("Cancel") { host.stop() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.muted))
    }
  }

  // MARK: hosted

  private func hosted(_ game: HostedGame) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      header("Your game is ready",
             game.onThisMac ? "Running on this Mac. Keep Pallago open while you play." : "Running on archipelago.gg.")
      VStack(alignment: .leading, spacing: 6) {
        Text("Send your friends this link").font(.system(size: 11)).foregroundStyle(c(.muted))
        HStack {
          Text(game.link).font(.system(size: 13, design: .monospaced)).foregroundStyle(c(.text))
            .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
          Spacer()
          Button(copied ? "Copied" : "Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(game.link, forType: .string)
            copied = true
          }
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(c(.accentText)).buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
        if game.link != game.address {
          note("Room address: \(game.address)", .muted)
        }
        if let password = game.password { note("Password: \(password)", .muted) }
        if game.onThisMac {
          note("Friends on other networks can join only if your router forwards port \(game.address.split(separator: ":").last ?? "") to this Mac.", .muted)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Playing too? Join as").font(.system(size: 11)).foregroundStyle(c(.muted))
        HStack(spacing: 10) {
          Picker("Player", selection: $me) {
            ForEach(host.players.map(\.name), id: \.self) { Text($0).tag($0) }
          }
          .labelsHidden().frame(width: 180)
          primaryButton("Join as \(me)", enabled: !me.isEmpty && !joining) { join(game) }
          if joining { ProgressView().controlSize(.small) }
        }
        if case .refused(let message) = client.status { note(message, .hint) }
      }
      .onAppear { if me.isEmpty { me = host.players.first?.name ?? "" } }
      HStack(spacing: 16) {
        if game.onThisMac {
          Button("Stop game") { host.stop() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.hint))
        }
        Button("Host another game") { host.reset(); copied = false }
          .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.muted))
      }
    }
  }

  private func join(_ game: HostedGame) {
    joining = true
    let (address, name, password) = (game.joinAddress, me, game.password)
    Task { await client.connect(address: address, slotName: name, password: password) }
  }

  // MARK: pieces

  private func header(_ title: String, _ subtitle: String) -> some View {
    HStack(spacing: 12) {
      tile(40)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.rounded(17)).foregroundStyle(c(.text)).accessibilityAddTraits(.isHeader)
        Text(subtitle).font(.system(size: 12)).foregroundStyle(c(.muted)).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func tile(_ size: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: size * 0.3)
      .fill(LinearGradient(colors: [c(.tileTop), c(.tileBottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }

  private func note(_ text: String, _ token: Token) -> some View {
    Text(text).font(.system(size: 12)).foregroundStyle(c(token)).fixedSize(horizontal: false, vertical: true)
  }

  private func primaryButton(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(c(.onAccent))
        .padding(.horizontal, 18).padding(.vertical, 6)
        .background(c(scheme == .dark ? .accent : .accentText), in: Capsule())
        .opacity(enabled ? 1 : 0.45)
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
    .keyboardShortcut(.defaultAction)
  }

  private var playerFileTypes: [UTType] {
    ["yaml", "yml"].compactMap { UTType(filenameExtension: $0) } + [.plainText]
  }

  // MARK: the app's host service

  @MainActor static let shared: HostService = {
    let service = HostService(launch: launchHostScript, workspace: applicationSupport.appendingPathComponent("Hosted"))
    // A game hosted on this Mac stops with the app.
    NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated { service.stop() }
    }
    return service
  }()

  private static var applicationSupport: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Pallago")
  }

  /// `host.py` with the bundled Python inside an .app, or the dev helper under `swift run`, like the availability helper.
  @MainActor private static func launchHostScript(_ arguments: [String]) throws -> HelperChannel? {
    let userDirectory = applicationSupport.appendingPathComponent("Archipelago")
    var config: HelperConfig
    if let resources = Bundle.main.resourceURL,
       let bundled = HelperConfig.bundled(resources: resources, userDirectory: userDirectory) {
      try FileManager.default.createDirectory(at: userDirectory, withIntermediateDirectories: true)
      config = bundled.running("host.py")
    } else if Bundle.main.bundleURL.pathExtension != "app", let dev = HelperConfig.development() {
      config = dev.running("host.py")
    } else {
      return nil
    }
    guard FileManager.default.fileExists(atPath: config.arguments[0]) else { return nil }
    config.arguments += arguments
    return try HelperProcess.launch(config)
  }
}
