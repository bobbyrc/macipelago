import PallagoCore
import SwiftUI
import UniformTypeIdentifiers

/// The first screen: drop a patch file, or pick one of the three ways in, or resume a recent room.
struct HomeView: View {
  let onPatch: (URL) -> Void
  let onJoin: (RecentRoom?) -> Void   // nil starts a fresh join; a recent room resumes it
  let onPlayerFile: () -> Void
  let onHost: () -> Void
  @AppStorage("recentRooms") private var recentData = Data()
  @State private var dropTargeted = false
  @State private var choosing = false
  @State private var note = ""
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }
  private var recents: [RecentRoom] { (try? JSONDecoder().decode([RecentRoom].self, from: recentData)) ?? [] }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("Ready to play?").font(.rounded(22)).foregroundStyle(c(.text))
          .accessibilityAddTraits(.isHeader)
        dropZone
        if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(c(.hint)) }
        HStack(spacing: 10) {
          entry("Join a game", "Paste the room link your host sent you", symbol: "person.2.fill") { onJoin(nil) }
          entry("Make my player file", "The settings file a host asks you for", symbol: "doc.text.fill", action: onPlayerFile)
          entry("Host a game", "Start a room for you and your friends", symbol: "house.fill", action: onHost)
        }
        if !recents.isEmpty { recentList }
      }
      .padding(28)
      .frame(maxWidth: 620)
      .frame(maxWidth: .infinity)
    }
    .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
      if case .success(let url) = result { open(url) }
    }
  }

  private var dropZone: some View {
    Button { choosing = true } label: {
      VStack(spacing: 8) {
        Image(systemName: "arrow.down")
          .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
          .frame(width: 44, height: 44)
          .background(LinearGradient(colors: [c(.tileTop), c(.tileBottom)], startPoint: .topLeading, endPoint: .bottomTrailing),
                      in: RoundedRectangle(cornerRadius: 12))
        Text("Drop your patch file here").font(.system(size: 15, weight: .semibold)).foregroundStyle(c(.text))
        Text("The file your host sent you, like .apemerald or .aplttp. Or click to choose it.")
          .font(.system(size: 12)).foregroundStyle(c(.muted))
      }
      .frame(maxWidth: .infinity).padding(.vertical, 28)
      .background(c(.accent).opacity(dropTargeted ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.accent).opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Drop your patch file here, or choose it")
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first else { return false }
      open(url)
      return true
    } isTargeted: { dropTargeted = $0 }
  }

  private func open(_ url: URL) {
    if isPatchFile(url) { note = ""; onPatch(url) }
    else { note = "\(url.lastPathComponent) isn't a patch file. Patch file names end in .ap and the game, like .apemerald." }
  }

  private func entry(_ title: String, _ detail: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 6) {
        Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(c(.accentText))
          .frame(height: 20, alignment: .leading)
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
        Text(detail).font(.system(size: 11)).foregroundStyle(c(.muted))
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(12)
      .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
      .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityHint(detail)
  }

  private var recentList: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("RECENT").font(.system(size: 11)).tracking(0.6).foregroundStyle(c(.muted))
      VStack(spacing: 0) {
        ForEach(Array(recents.enumerated()), id: \.element.id) { index, room in
          if index > 0 { c(.separator).frame(height: 1) }
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Text(room.game.isEmpty ? room.target : room.game).font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
              Text("\(room.name) · \(roomLabel(room.target))").font(.system(size: 11)).foregroundStyle(c(.muted))
            }
            Spacer()
            Button("Resume") { onJoin(room) }.buttonStyle(AccentButtonStyle())
              .accessibilityLabel("Resume \(room.game) as \(room.name)")
          }
          .padding(.horizontal, 14).padding(.vertical, 10)
        }
      }
      .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
    }
  }

  /// A room link reads as its host ("archipelago.gg room"); an address is shown as typed.
  private func roomLabel(_ target: String) -> String {
    if case .link(let link) = parseJoinTarget(target) { return "\(link.host) room" }
    return target
  }
}

/// The filled accent capsule used for each screen's main action.
struct AccentButtonStyle: ButtonStyle {
  var enabled = true
  @Environment(\.colorScheme) private var scheme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(Theme.color(.onAccent, scheme))
      .padding(.horizontal, 16).padding(.vertical, 5)
      .background(Theme.color(scheme == .dark ? .accent : .accentText, scheme), in: Capsule())
      .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
  }
}
