import MacipelagoCore
import SwiftUI

/// Stand-in for the Getting started flow: just enough to reach a room.
struct ConnectView: View {
  let status: ConnectionStatus
  let client: APClient
  @AppStorage("lastAddress") private var address = ""
  @AppStorage("lastSlot") private var slot = ""
  @State private var password = ""  // never persisted
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }
  private var connecting: Bool { status == .connecting }
  private var canConnect: Bool {
    !connecting && !address.trimmingCharacters(in: .whitespaces).isEmpty && !slot.trimmingCharacters(in: .whitespaces).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Connect to a room").font(.rounded(17)).foregroundStyle(c(.text))
        .accessibilityAddTraits(.isHeader)
      field("Room address") { TextField("archipelago.gg:38281", text: $address) }
      field("Player name") { TextField("", text: $slot) }
      field("Password (optional)") { SecureField("", text: $password) }
      if case .refused(let message) = status {
        Text(message).font(.system(size: 12)).foregroundStyle(c(.hint))
      }
      HStack(spacing: 10) {
        Button(action: connect) {
          Text("Connect")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(c(.onAccent))
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(c(scheme == .dark ? .accent : .accentText), in: Capsule())
            .opacity(canConnect ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!canConnect)
        .keyboardShortcut(.defaultAction)
        if connecting {
          ProgressView().controlSize(.small)
          Button("Cancel") { client.disconnect() }
            .buttonStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(c(.muted))
            .accessibilityLabel("Cancel")
        }
      }
    }
    .padding(22)
    .frame(width: 340)
    .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func field<F: View>(_ title: String, @ViewBuilder _ content: () -> F) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 11)).foregroundStyle(c(.muted))
      content()
        .textFieldStyle(.plain)
        .font(.system(size: 13)).foregroundStyle(c(.text))
        .onSubmit(connect)
        .accessibilityLabel(title)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
    }
  }

  private func connect() {
    guard canConnect else { return }
    let (a, s, p) = (address.trimmingCharacters(in: .whitespaces), slot.trimmingCharacters(in: .whitespaces), password)
    Task { await client.connect(address: a, slotName: s, password: p.isEmpty ? nil : p) }
  }
}
