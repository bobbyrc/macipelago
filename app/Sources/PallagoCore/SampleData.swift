import Foundation

/// Display data for the tracker mockup. Built by applying packets, so it exercises the reducer.
public enum SampleData {
  public static let emerald: SessionState = {
    // name, total checks, checks done, label for the first check (the rest are "Item n")
    let regions: [(name: String, total: Int, done: Int, first: String)] = [
      ("Littleroot Town", 6, 6, "Starter Bag"),
      ("Route 101", 6, 6, "Item"),
      ("Oldale Town", 5, 5, "Poke Mart"),
      ("Route 102", 18, 9, "Item"),
      ("Petalburg City", 20, 6, "Gym Leader"),
      ("Rustboro City", 20, 8, "Devon Scientist"),
      ("Petalburg Woods", 16, 4, "Item"),
      ("Route 104", 17, 5, "Item"),
      ("Route 116", 16, 3, "Item"),
      ("Dewford Town", 15, 4, "Item"),
      ("Granite Cave", 22, 3, "Item"),
      ("Mt. Chimney", 33, 2, "Item"),
    ]

    var locations: [String: Int] = [:]
    var checked: [Int] = []
    var missing: [Int] = []
    var available: Set<Int> = []
    // how many of each region's not-done checks are reachable in the demo
    let reachable = ["Route 102": 3, "Petalburg City": 3, "Rustboro City": 3, "Petalburg Woods": 3, "Route 104": 2]
    var nextID = 1
    for region in regions {
      for i in 1...region.total {
        let label = i == 1 ? region.first : "Item \(i)"
        locations["\(region.name) - \(label)"] = nextID
        if i <= region.done { checked.append(nextID) } else {
          missing.append(nextID)
          if i - region.done <= reachable[region.name, default: 0] { available.insert(nextID) }
        }
        nextID += 1
      }
    }

    let emeraldItems = ["Rare Candy": 5, "Potion": 6, "Poke Ball": 7, "Hyper Potion": 8, "Oran Berry": 9, "Max Ether": 10]
    let otherItems = ["Hookshot": 5, "Bomb Bag": 6, "Ice Beam": 7]
    let now = Date()
    var state = SessionState()
    state.room = "archipelago.gg:38281"

    apply(.roomInfo(seedName: "Mara's Multiworld", passwordRequired: false, games: ["Pokemon Emerald", "Other"]),
          to: &state, now: now)
    apply(.dataPackage(games: [
      "Pokemon Emerald": GameData(item_name_to_id: emeraldItems, location_name_to_id: locations),
      "Other": GameData(item_name_to_id: otherItems, location_name_to_id: [:]),
    ]), to: &state, now: now)
    apply(.connected(
      team: 0, slot: 1,
      players: [
        NetworkPlayer(team: 0, slot: 1, alias: "Bridge", name: "Bridge"),
        NetworkPlayer(team: 0, slot: 2, alias: "Mara", name: "Mara"),
      ],
      missing: missing, checked: checked,
      slotGames: [1: "Pokemon Emerald", 2: "Other"]), to: &state, now: now)
    apply(.receivedItems(index: 0, items: [
      NetworkItem(item: 5, location: 101, player: 2, flags: 0),  // Hookshot
      NetworkItem(item: 6, location: 102, player: 1, flags: 0),  // Potion
      NetworkItem(item: 9, location: 103, player: 1, flags: 0),  // Oran Berry
      NetworkItem(item: 6, location: 104, player: 2, flags: 0),  // Bomb Bag
      NetworkItem(item: 5, location: 105, player: 1, flags: 0),  // Rare Candy
      NetworkItem(item: 7, location: 106, player: 2, flags: 1),  // Ice Beam
    ]), to: &state, now: now)

    // Oldest first, so the newest ends up at the top of the activity list.
    let activity: [NetworkItem] = [
      NetworkItem(item: 5, location: 201, player: 2, flags: 0),  // received Rare Candy from Mara
      NetworkItem(item: 5, location: 202, player: 1, flags: 0),  // sent Hookshot to Mara
      NetworkItem(item: 6, location: 203, player: 0, flags: 0),  // received Potion from Server
      NetworkItem(item: 7, location: 204, player: 1, flags: 0),  // sent Ice Beam to Mara
      NetworkItem(item: 8, location: 205, player: 1, flags: 0),  // received Hyper Potion from Bridge
    ]
    let receivers = [1, 2, 1, 2, 1]
    for (offset, (item, receiving)) in zip(activity, receivers).enumerated() {
      apply(.printJSON(type: "ItemSend", data: [], receiving: receiving, item: item),
            to: &state, now: now.addingTimeInterval(TimeInterval(-300 + offset * 60)))
    }
    state.availability = .ready(available)
    return state
  }()
}
