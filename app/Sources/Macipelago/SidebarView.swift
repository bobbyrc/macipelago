import MacipelagoCore
import SwiftUI

struct SidebarView: View {
  let game: String
  let slotName: String
  let status: ConnectionStatus
  let done: Int
  let total: Int
  let disconnect: () -> Void
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 10) {
        RoundedRectangle(cornerRadius: 12)
          .fill(LinearGradient(colors: [c(.tileTop), c(.tileBottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
          .frame(width: 34, height: 34)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text(game.isEmpty ? "Archipelago" : game)
            .font(.rounded(13)).foregroundStyle(c(.sidebarText))
          if !slotName.isEmpty {
            Text("Playing as \(slotName)").font(.system(size: 11)).foregroundStyle(c(.sidebarMuted))
          }
        }
      }
      .padding(.horizontal, 8).padding(.bottom, 14)

      HStack {
        Text("Tracker").font(.system(size: 13, weight: .semibold))
        Spacer()
        Pill(text: "\(done) / \(total)", style: .onDark)
      }
      .foregroundStyle(c(.sidebarText))
      .padding(.horizontal, 10).padding(.vertical, 7)
      .background(c(.sidebarSelection), in: RoundedRectangle(cornerRadius: 12))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Tracker, \(done) of \(total) done")

      Spacer(minLength: 120)
      statusCard
    }
    .padding(.horizontal, 10).padding(.vertical, 14)
    .frame(width: 196)
    .frame(maxHeight: .infinity)
    .background(c(.sidebar))
  }

  private var statusCard: some View {
    let (label, dot): (String, Color) = switch status {
    case .connected: ("Connected", c(.accent))
    case .connecting: ("Connecting…", c(.amber))
    case .reconnecting: ("Reconnecting…", c(.amber))
    default: ("Not connected", c(.sidebarMuted))
    }
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Circle().fill(dot).frame(width: 8, height: 8)
        Text(label)
      }
      .accessibilityElement(children: .combine)
      Button("Disconnect", action: disconnect)
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(c(.sidebarMuted))
    }
    .font(.system(size: 12))
    .foregroundStyle(c(.sidebarText))
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(c(.statusCard), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.statusBorder)))
  }
}
