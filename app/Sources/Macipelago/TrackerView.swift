import MacipelagoCore
import SwiftUI

struct TrackerView: View {
  let regions: [Region]  // unfiltered, computed once by the caller
  let done: Int
  let total: Int
  @State private var filter: TrackerFilter = .left
  @State private var overrides: [String: Bool] = [:]  // region name -> expanded, once the user has toggled it
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    let shown = MacipelagoCore.filter(regions, by: filter)
    let counts = Dictionary(regions.map { ($0.name, ($0.done, $0.total)) }, uniquingKeysWith: { first, _ in first })
    let fewRegions = regions.count <= 3
    let finished = total > 0 && done == total

    VStack(alignment: .leading, spacing: 0) {
      header(finished: finished)
      if shown.isEmpty {
        emptyState()
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(shown) { region in
              let (regionDone, regionTotal) = counts[region.name] ?? (0, 0)
              let expanded = overrides[region.name] ?? (!(regionDone == regionTotal && regionTotal > 0) && fewRegions)
              RegionRow(name: region.name, done: regionDone, total: regionTotal, expanded: expanded) {
                overrides[region.name] = !expanded
              }
              if expanded {
                ForEach(region.checks) { CheckRow(check: $0) }
              }
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func header(finished: Bool) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 14) {
        if finished {
          HStack(spacing: 6) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(c(.accent)).accessibilityHidden(true)
            Text("All \(total) checks done!")
          }
          .font(.rounded(17)).foregroundStyle(c(.text)).accessibilityAddTraits(.isHeader)
        } else {
          Text("\(done) of \(total) checks").font(.rounded(17)).foregroundStyle(c(.text)).accessibilityAddTraits(.isHeader)
        }
        ProgressBar(done: done, total: total)
      }
      Segmented(options: [.left, .all, .done], label: \.rawValue, selection: $filter)
    }
    .padding(.horizontal, 18).padding(.vertical, 16)
    .overlay(alignment: .bottom) { c(.separator).frame(height: 1) }
  }

  private func emptyState() -> some View {
    let message = switch filter {
    case .done: "Nothing checked yet. Go find something!"
    case .left: "Nothing left. You found it all."
    case .all: "No checks in this game yet."
    case .available: "Nothing reachable right now. New items will open more up."
    }
    return Text(message)
      .font(.system(size: 13)).foregroundStyle(c(.muted))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct RegionRow: View {
  let name: String
  let done: Int
  let total: Int
  let expanded: Bool
  let toggle: () -> Void
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    Button(action: toggle) {
      HStack(spacing: 12) {
        HStack(spacing: 6) {
          Image(systemName: expanded ? "chevron.down" : "chevron.right")
            .font(.system(size: 9, weight: .bold)).frame(width: 10)
          Text(name).font(.rounded(13)).lineLimit(1)
        }
        .frame(width: 150, alignment: .leading)
        .foregroundStyle(Theme.color(.text, scheme))
        ProgressBar(done: done, total: total)
        Text("\(done) / \(total)")
          .font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.color(.muted, scheme))
      }
      .padding(.horizontal, 16).padding(.vertical, 11)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay(alignment: .bottom) { Theme.color(.separator, scheme).frame(height: 1) }
    .accessibilityLabel("\(name), \(done) of \(total) done")
    .accessibilityValue(expanded ? "expanded" : "collapsed")
  }
}

private struct CheckRow: View {
  let check: Check
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: check.done ? "checkmark.circle.fill" : "circle")
        .font(.system(size: 15))
        .foregroundStyle(Theme.color(check.done ? .accent : .muted, scheme))
      Text(check.name)
        .strikethrough(check.done)
        .foregroundStyle(Theme.color(check.done ? .muted : .text, scheme))
      Spacer()
    }
    .font(.system(size: 13))
    .padding(.leading, 36).padding(.trailing, 16).padding(.vertical, 7)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(check.name), \(check.done ? "done" : "not done")")
  }
}
