import AppKit

enum AppleDevice {
  static func execute(_ args: [String]) -> Data? {
    run(["devicectl"] + args + ["--timeout", "6", "--quiet"], executable: "/usr/bin/xcrun")
  }
  static func devices() -> [Device] {
    guard let data = execute(["list", "devices", "--json-output", "-"]) else { return [] }
    return parse(data)
  }
  static func parse(_ data: Data) -> [Device] {
    typealias Dict = [String: Any]
    guard let json = try? JSONSerialization.jsonObject(with: data) as? Dict,
      let result = json["result"] as? Dict, let rows = result["devices"] as? [Dict]
    else { return [] }
    return rows.compactMap { row in
      let properties = row["properties"] as? Dict
      let legacy = row["connectionProperties"] as? Dict
      let connection = properties?["connection"] as? Dict
      let state =
        (connection?["state"] as? String ?? legacy?["tunnelState"] as? String ?? "unavailable")
        .lowercased()
      guard let hw = properties?["hardware"] as? Dict ?? row["hardwareProperties"] as? Dict,
        let family = hw["deviceType"] as? String, ["iPhone", "iPad"].contains(family),
        let identifier = row["identifier"] as? String,
        !["unavailable", "disconnected", "offline", "unknown"].contains(state)
      else { return nil }
      let type = legacy?["transportType"] as? String
      let paired =
        (legacy?["pairingState"] as? String ?? connection?["pairingState"] as? String) != "unpaired"
      return Device(
        id: "ios:" + identifier, state: paired ? "device" : "unauthorized",
        model: hw["marketingName"] as? String ?? family, link: type == "wired" ? "iOS · USB" : "iOS"
      )
    }
  }
  static func capture(_ id: String) -> Data? {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: url) }
    guard
      execute([
        "device", "capture", "screenshot", "--device", String(id.dropFirst(4)), "--destination",
        url.path,
      ]) != nil
    else { return nil }
    return try? Data(contentsOf: url)
  }
  static func rotate(_ id: String) -> Bool {
    execute(["device", "orientation", "rotate", "--device", String(id.dropFirst(4)), "right"])
      != nil
  }
}
