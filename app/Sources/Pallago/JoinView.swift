import PallagoCore
import SwiftUI

/// Join a room someone else hosts: paste the link, pick your name, join. Closes itself once connected.
struct JoinView: View {
  let store: SessionStore
  let client: APClient
  let resume: RecentRoom?   // set when Home's Resume opened this screen: joins straight away
  let onDone: () -> Void

  private enum Step: Equatable {
    case link
    case looking
    case name(address: String, players: [RoomStatus.Player])   // empty players: type the name
  }

  @AppStorage("lastAddress") private var target = ""   // the link or address; `mise run dev` pre-fills it
  @AppStorage("lastSlot") private var name = ""
  @AppStorage("recentRooms") private var recentData = Data()
  @State private var password = ""   // never persisted
  @State private var step = Step.link
  @State private var error = ""
  @State private var joinedTarget = ""
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }
  private var status: ConnectionStatus { client.status }
  private var connecting: Bool { status == .connecting }
  private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Button { client.disconnect(); onDone() } label: { Label("Home", systemImage: "chevron.left") }
        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(c(.muted))
      Text("Join a game").font(.rounded(17)).foregroundStyle(c(.text))
        .accessibilityAddTraits(.isHeader)
      switch step {
      case .link, .looking: linkStep
      case .name(let address, let players): nameStep(address: address, players: players)
      }
      if !error.isEmpty {
        Text(error).font(.system(size: 12)).foregroundStyle(c(.hint))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(22)
    .frame(width: 380)
    .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .task {
      guard let resume else { return }
      target = resume.target
      name = resume.name
      await lookUp(thenJoin: true)
    }
    .onChange(of: status) { _, new in
      switch new {
      case .connected:
        let room = RecentRoom(target: joinedTarget, name: trimmedName, game: store.state.game)
        let list = (try? JSONDecoder().decode([RecentRoom].self, from: recentData)) ?? []
        recentData = (try? JSONEncoder().encode(remember(room, in: list))) ?? recentData
        onDone()
      case .refused(let message): error = message
      default: break
      }
    }
  }

  private var linkStep: some View {
    VStack(alignment: .leading, spacing: 14) {
      field("Room link") {
        TextField("https://archipelago.gg/room/…", text: $target).onSubmit { Task { await lookUp() } }
      }
      Text("Your host sends a link like archipelago.gg/room/… or an address like archipelago.gg:38281.")
        .font(.system(size: 11)).foregroundStyle(c(.muted))
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 10) {
        let ready = step == .link && !target.trimmingCharacters(in: .whitespaces).isEmpty
        Button("Continue") { Task { await lookUp() } }
          .buttonStyle(AccentButtonStyle(enabled: ready)).disabled(!ready)
          .keyboardShortcut(.defaultAction)
        if step == .looking || connecting { ProgressView().controlSize(.small) }
      }
    }
  }

  private func nameStep(address: String, players: [RoomStatus.Player]) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      if players.isEmpty {
        field("Your player name") { TextField("The name in your player file", text: $name).onSubmit(join) }
      } else {
        Text("Who are you?").font(.system(size: 11)).foregroundStyle(c(.muted))
        ScrollView {
          VStack(spacing: 0) {
            ForEach(players, id: \.self) { player in playerRow(player) }
          }
        }
        .frame(height: min(CGFloat(players.count) * 32, 224))   // a row is about 32 pt; long lists scroll
        .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
      }
      field("Password (only if your host set one)") { SecureField("", text: $password).onSubmit(join) }
      HStack(spacing: 10) {
        Button("Join", action: join)
          .buttonStyle(AccentButtonStyle(enabled: canJoin)).disabled(!canJoin)
          .keyboardShortcut(.defaultAction)
        if connecting {
          ProgressView().controlSize(.small)
          Button("Cancel") { client.disconnect() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.muted))
        } else {
          Button("Back") { step = .link; error = "" }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(c(.muted))
        }
      }
      Text("Room: \(address)").font(.system(size: 11)).foregroundStyle(c(.muted))
    }
  }

  private func playerRow(_ player: RoomStatus.Player) -> some View {
    let on = player.name == trimmedName
    return Button { name = player.name } label: {
      HStack {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? c(.accent) : c(.muted))
        Text(player.name).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(c(.text))
        Spacer()
        Text(player.game).font(.system(size: 11)).foregroundStyle(c(.muted))
      }
      .padding(.horizontal, 10).padding(.vertical, 7)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(player.name), \(player.game)")
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  private var canJoin: Bool { !connecting && !trimmedName.isEmpty }

  private func field<F: View>(_ title: String, @ViewBuilder _ content: () -> F) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 11)).foregroundStyle(c(.muted))
      content()
        .textFieldStyle(.plain)
        .font(.system(size: 13)).foregroundStyle(c(.text))
        .accessibilityLabel(title)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
    }
  }

  /// Works out the room's address (asking the website for a room link), then shows the name step.
  private func lookUp(thenJoin: Bool = false) async {
    guard step == .link else { return }
    error = ""
    switch parseJoinTarget(target) {
    case nil:
      error = "That doesn't look like a room link. It should look like https://archipelago.gg/room/… or archipelago.gg:38281."
    case .address(let address):
      step = .name(address: address, players: [])
    case .link(let link):
      step = .looking
      do throws(JoinError) {
        let room = try await fetchRoom(link)
        step = .name(address: room.address, players: room.players)
        // A name that isn't in this room (left over from another game) would only be refused.
        if !room.players.contains(where: { $0.name == trimmedName }) { name = room.players.count == 1 ? room.players[0].name : "" }
      } catch {
        step = .link
        self.error = error.message
        return
      }
    }
    guard thenJoin, !Task.isCancelled else { return }   // the player may have left for Home meanwhile
    if canJoin { join() } else { error = "Your saved name isn't in this room any more. Pick your name, then press Join." }
  }

  private func join() {
    guard canJoin, case .name(let address, _) = step else { return }
    error = ""
    switch parseJoinTarget(target) {   // one Recent entry per room however the link was typed
    case .link(let link): joinedTarget = link.canonical
    default: joinedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let (n, p) = (trimmedName, password)
    Task { await client.connect(address: address, slotName: n, password: p.isEmpty ? nil : p) }
  }
}
