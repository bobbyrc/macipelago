import PallagoCore
import SwiftUI

/// Stub: the play stream replaces this file.
struct PlayView: View {
  let patch: URL
  let client: APClient
  let onDone: () -> Void
  init(patch: URL, client: APClient, onDone: @escaping () -> Void) { self.patch = patch; self.client = client; self.onDone = onDone }
  var body: some View {
    VStack(spacing: 12) {
      Text("Play \(patch.lastPathComponent)")
      Button("Back", action: onDone)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
