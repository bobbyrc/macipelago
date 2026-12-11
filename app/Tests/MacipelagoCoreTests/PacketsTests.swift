import Testing
import Foundation
@testable import MacipelagoCore

@Test func decodesConnected() throws {
  let json = #"[{"cmd":"Connected","team":0,"slot":1,"players":[{"team":0,"slot":1,"alias":"Bridge","name":"Bridge"}],"missing_locations":[11,12],"checked_locations":[10],"slot_data":{"x":1},"slot_info":{"1":{"name":"Bridge","game":"Pokemon Emerald","type":1,"group_members":[]}},"hint_points":0}]"#
  #expect(try decodePackets(json) == [.connected(team: 0, slot: 1, players: [.init(team: 0, slot: 1, alias: "Bridge", name: "Bridge")], missing: [11, 12], checked: [10], slotGames: [1: "Pokemon Emerald"], slotData: .object(["x": .int(1)]))])
}
@Test func decodesSeveralPacketsInOneFrame() throws {
  let json = #"[{"cmd":"ReceivedItems","index":0,"items":[{"item":5,"location":10,"player":1,"flags":1,"class":"NetworkItem"}]},{"cmd":"RoomUpdate","checked_locations":[11]}]"#
  #expect(try decodePackets(json) == [.receivedItems(index: 0, items: [.init(item: 5, location: 10, player: 1, flags: 1)]), .roomUpdate(checked: [11])])
}
@Test func unknownCommandAndExtraFieldsDoNotThrow() throws {
  #expect(try decodePackets(#"[{"cmd":"FromTheFuture","x":[1,{"y":2}]},{"cmd":"RoomUpdate","players":[],"brand_new":true}]"#) == [.unknown(cmd: "FromTheFuture"), .roomUpdate(checked: nil)])
}
@Test func decodesItemSendPrintJSON() throws {
  let json = #"[{"cmd":"PrintJSON","type":"ItemSend","receiving":1,"item":{"item":5,"location":10,"player":2,"flags":1},"data":[{"type":"player_id","text":"2"},{"text":" sent "}]}]"#
  #expect(try decodePackets(json) == [.printJSON(type: "ItemSend", data: [.init(type: "player_id", text: "2", player: nil, flags: nil), .init(type: nil, text: " sent ", player: nil, flags: nil)], receiving: 1, item: .init(item: 5, location: 10, player: 2, flags: 1))])
}
@Test func encodesConnectWithFixedTrackerValues() throws {
  let obj = try JSONSerialization.jsonObject(with: Data(encodePackets([.connect(name: "Bridge", password: nil, uuid: "u")]).utf8)) as! [[String: Any]]
  #expect(obj[0]["cmd"] as? String == "Connect")
  #expect(obj[0]["game"] as? String == "")
  #expect(obj[0]["tags"] as? [String] == ["Tracker"])
  #expect(obj[0]["items_handling"] as? Int == 7)
  #expect(obj[0]["slot_data"] as? Bool == true)
  #expect((obj[0]["version"] as? [String: Any])?["class"] as? String == "Version")
  #expect(obj[0]["password"] is NSNull || obj[0]["password"] == nil)
}

@Test func jsonValueKeepsIntegersAndNesting() throws {
  let v = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"a":3,"b":1.5,"c":[true,null,"s"],"d":{"HM02 Fly":0}}"#.utf8))
  #expect(v == .object(["a": .int(3), "b": .double(1.5), "c": .array([.bool(true), .null, .string("s")]), "d": .object(["HM02 Fly": .int(0)])]))
  #expect(String(decoding: try JSONEncoder().encode(JSONValue.int(3)), as: UTF8.self) == "3")
}
