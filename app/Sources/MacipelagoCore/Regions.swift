import Foundation

public struct Check: Identifiable, Equatable, Sendable {
  public var id: Int
  public var name: String
  public var done: Bool

  public init(id: Int, name: String, done: Bool) {
    self.id = id
    self.name = name
    self.done = done
  }
}

public struct Region: Identifiable, Equatable, Sendable {
  public var name: String
  public var checks: [Check]

  public init(name: String, checks: [Check]) {
    self.name = name
    self.checks = checks
  }

  public var id: String { name }
  public var done: Int { checks.filter(\.done).count }
  public var total: Int { checks.count }
  public var finished: Bool { total > 0 && done == total }
}

public enum TrackerFilter: String, CaseIterable, Sendable {
  case all = "All", left = "Left", done = "Done"
}

private let regionSeparator = " - "

private func alphabetical(_ a: String, _ b: String) -> Bool {
  a.localizedStandardCompare(b) == .orderedAscending
}

/// names: location id -> full name. Grouped by the text before the first " - " when at least half the names contain it; otherwise one region named "All checks".
public func buildRegions(names: [Int: String], checked: Set<Int>) -> [Region] {
  let grouped = names.values.filter { $0.range(of: regionSeparator) != nil }.count * 2 >= names.count
  var buckets: [String: [Check]] = [:]
  for (id, full) in names {
    var region = "All checks"
    var name = full
    if grouped {
      if let separator = full.range(of: regionSeparator) {
        region = String(full[..<separator.lowerBound])
        name = String(full[separator.upperBound...])
      } else {
        region = "Other"
      }
    }
    buckets[region, default: []].append(Check(id: id, name: name, done: checked.contains(id)))
  }
  let regions = buckets.map { name, checks in
    Region(name: name, checks: checks.sorted { a, b in
      if a.done != b.done { return !a.done }
      if a.name != b.name { return alphabetical(a.name, b.name) }
      return a.id < b.id
    })
  }
  return regions.sorted { a, b in
    if a.finished != b.finished { return !a.finished }
    if a.name != b.name { return alphabetical(a.name, b.name) }
    return a.name < b.name
  }
}

/// Keeps the checks matching the filter and drops regions left empty; region order is preserved.
public func filter(_ regions: [Region], by filter: TrackerFilter) -> [Region] {
  guard filter != .all else { return regions }
  return regions.compactMap { region in
    let checks = region.checks.filter { filter == .done ? $0.done : !$0.done }
    return checks.isEmpty ? nil : Region(name: region.name, checks: checks)
  }
}
