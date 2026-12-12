import SwiftUI

/// Stub: the player-file stream replaces this file.
struct PlayerFileView: View {
  let onDone: () -> Void
  init(onDone: @escaping () -> Void) { self.onDone = onDone }
  var body: some View {
    VStack(spacing: 12) {
      Text("Make my player file")
      Button("Back", action: onDone)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
