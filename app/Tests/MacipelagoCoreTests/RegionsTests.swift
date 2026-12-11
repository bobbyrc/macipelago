import Testing
@testable import MacipelagoCore

let emerald = [1: "Route 102 - Item", 2: "Route 102 - Hidden Item", 3: "Petalburg City - Gym Leader", 4: "Champion"]
@Test func groupsByPrefix() {
  let r = buildRegions(names: emerald, checked: [])
  #expect(r.map(\.name) == ["Other", "Petalburg City", "Route 102"])
  #expect(r[2].checks.map(\.name) == ["Hidden Item", "Item"])
}
@Test func namesWithoutSeparatorShareOneOtherRegion() {
  let r = buildRegions(names: [1: "A - x", 2: "A - y", 3: "Boss", 4: "Champion"], checked: [])
  #expect(r.map(\.name) == ["A", "Other"])
  #expect(r[1].checks.map(\.name) == ["Boss", "Champion"])
}
@Test func exactlyHalfWithSeparatorStillGroups() {
  #expect(buildRegions(names: [1: "A - x", 2: "Boss"], checked: []).map(\.name) == ["A", "Other"])
}
@Test func fewSeparatorsMeansOneFlatList() {
  let r = buildRegions(names: [1: "Boss Key", 2: "Ancient Chest", 3: "Cave - Pot"], checked: [])
  #expect(r.map(\.name) == ["All checks"])
  #expect(r[0].checks.map(\.name) == ["Ancient Chest", "Boss Key", "Cave - Pot"])
}
@Test func doneChecksSinkAndFinishedRegionsSortLast() {
  let r = buildRegions(names: emerald, checked: [1, 4])
  #expect(r.map(\.name) == ["Petalburg City", "Route 102", "Other"])
  #expect(r[1].checks.map(\.done) == [false, true])
  #expect((r[1].done, r[1].total, r[2].finished) == (1, 2, true))
}
@Test func filters() {
  let r = buildRegions(names: emerald, checked: [1, 4])
  #expect(filter(r, by: .left).map(\.name) == ["Petalburg City", "Route 102"])
  #expect(filter(r, by: .done).flatMap(\.checks).map(\.id).sorted() == [1, 4])
  #expect(filter(r, by: .all) == r)
}
@Test func emptyInputGivesNoRegions() { #expect(buildRegions(names: [:], checked: []).isEmpty) }
