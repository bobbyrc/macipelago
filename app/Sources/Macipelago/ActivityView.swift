import MacipelagoCore
import SwiftUI

struct ActivityView: View {
  let activity: [Activity]
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("ACTIVITY")
        .font(.system(size: 11)).tracking(0.66).foregroundStyle(c(.muted))
        .accessibilityAddTraits(.isHeader)
      if activity.isEmpty {
        Text("Items you send and receive will show up here.")
          .font(.system(size: 12)).foregroundStyle(c(.muted))
      } else {
        TimelineView(.periodic(from: .now, by: 60)) { context in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(activity) { entry in
                row(entry, now: context.date)
                if entry.id != activity.last?.id { c(.separator).frame(height: 1) }
              }
            }
          }
        }
      }
    }
    .padding(.horizontal, 14).padding(.vertical, 16)
    .frame(width: 210, alignment: .topLeading)
    .frame(maxHeight: .infinity, alignment: .top)
  }

  private func row(_ entry: Activity, now: Date) -> some View {
    let received = entry.kind == .received
    return VStack(alignment: .leading, spacing: 2) {
      (Text(received ? "Received " : "You sent ") + Text(entry.item).bold())
        .font(.system(size: 12)).foregroundStyle(c(.text))
      Text("\(received ? "from" : "to") \(entry.otherPlayer) · \(relativeTime(from: entry.at, now: now))")
        .font(.system(size: 11)).foregroundStyle(c(.muted))
    }
    .padding(.vertical, 8)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

/// Minute-granularity "just now" / "N min ago" / "N hr ago" / "N d ago".
func relativeTime(from date: Date, now: Date) -> String {
  let seconds = Int(now.timeIntervalSince(date))
  switch seconds {
  case ..<60: return "just now"
  case ..<3600: return "\(seconds / 60) min ago"
  case ..<86400: return "\(seconds / 3600) hr ago"
  default: return "\(seconds / 86400) d ago"
  }
}
