import PallagoCore
import SwiftUI

/// Stub: the host stream replaces this file.
struct HostView: View {
  let client: APClient
  let onDone: () -> Void
  init(client: APClient, onDone: @escaping () -> Void) { self.client = client; self.onDone = onDone }
  var body: some View {
    VStack(spacing: 12) {
      Text("Host a game")
      Button("Back", action: onDone)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
