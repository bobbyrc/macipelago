import MacipelagoCore
import SwiftUI

struct TrackerView: View {
  let regions: [Region]  // unfiltered, computed once by the caller
  let done: Int
  let total: Int
  let availability: Availability
  @State private var filter: TrackerFilter
  @State private var overrides: [String: Bool] = [:]  // region name -> expanded, once the user has toggled it
  @Environment(\.colorScheme) private var scheme

  init(regions: [Region], done: Int, total: Int, availability: Availability) {
    self.regions = regions
    self.done = done
    self.total = total
    self.availability = availability
    _filter = State(initialValue: availability.isReady ? .available : .left)
  }

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    let shown = MacipelagoCore.filter(regions, by: filter)
    let counts = Dictionary(regions.map { ($0.name, ($0.done, $0.total, $0.available)) }, uniquingKeysWith: { first, _ in first })
    let fewRegions = regions.count <= 3
    let fewAvailable = regions.filter { $0.available > 0 }.count <= 3
    let finished = total > 0 && done == total

    VStack(alignment: .leading, spacing: 0) {
      header(finished: finished)
      if shown.isEmpty {
        emptyState()
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(shown) { region in
              let (regionDone, regionTotal, regionAvailable) = counts[region.name] ?? (0, 0, 0)
              let expanded = overrides[region.name]
                ?? ((!(regionDone == regionTotal && regionTotal > 0) && fewRegions) || (regionAvailable > 0 && fewAvailable))
              RegionRow(name: region.name, done: regionDone, total: regionTotal, available: regionAvailable, expanded: expanded) {
                overrides[region.name] = !expanded
              }
              if expanded {
                ForEach(region.checks) { CheckRow(check: $0, availabilityReady: availability.isReady) }
              }
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .onChange(of: availability.isReady) { _, ready in
      // All and Done survive the switch; Available and Left swap places.
      if ready, filter == .left { filter = .available } else if !ready, filter == .available { filter = .left }
    }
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
        if case .ready = availability {
          Pill(text: "\(regions.reduce(0) { $0 + $1.available }) available now", style: .accent)
        }
      }
      Segmented(options: availability.isReady ? [.available, .all, .done] : [.left, .all, .done], label: \.rawValue, selection: $filter)
      availabilityNote()
    }
    .padding(.horizontal, 18).padding(.vertical, 16)
    .overlay(alignment: .bottom) { c(.separator).frame(height: 1) }
  }

  @ViewBuilder private func availabilityNote() -> some View {
    switch availability {
    case .working:
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text(AvailabilityNote.working)
      }
      .font(.system(size: 12)).foregroundStyle(c(.muted))
    case .off(let note) where !note.isEmpty:
      HStack(spacing: 6) {
        Image(systemName: "info.circle").accessibilityHidden(true)
        Text(note)
      }
      .font(.system(size: 12)).foregroundStyle(c(.muted))
    default:
      EmptyView()
    }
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
  let available: Int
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
        if available > 0 { Pill(text: "\(available) available", style: .accent) }
        Text("\(done) / \(total)")
          .font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.color(.muted, scheme))
      }
      .padding(.horizontal, 16).padding(.vertical, 11)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay(alignment: .bottom) { Theme.color(.separator, scheme).frame(height: 1) }
    .accessibilityLabel("\(name), \(done) of \(total) done\(available > 0 ? ", \(available) available" : "")")
    .accessibilityValue(expanded ? "expanded" : "collapsed")
  }
}

private struct CheckRow: View {
  let check: Check
  let availabilityReady: Bool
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
      if check.available { Pill(text: "available", style: .accent) }
      else if availabilityReady && !check.done { Pill(text: "not yet reachable", style: .muted) }
    }
    .font(.system(size: 13))
    .padding(.leading, 36).padding(.trailing, 16).padding(.vertical, 7)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(check.name), \(check.done ? "done" : check.available ? "available" : availabilityReady ? "not yet reachable" : "not done")")
  }
}

private extension Availability {
  var isReady: Bool { if case .ready = self { true } else { false } }
}
