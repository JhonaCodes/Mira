import SwiftUI

struct Device: Identifiable, Equatable {
  let id: String, state: String, model: String, link: String
  var udid: String? = nil
  var sourceName: String? = nil
  var apple: Bool { id.hasPrefix("ios:") }
  var ready: Bool { state == "device" }
  var hint: String {
    switch state {
    case "unauthorized":
      return apple
        ? "Desbloqueá el iPhone y aceptá Confiar en esta Mac."
        : "Desbloqueá el dispositivo y aceptá la depuración USB."
    case "device": return link
    default: return "Sin conexión. Volvé a conectar el dispositivo."
    }
  }
  static func parse(_ text: String) -> [Device] {
    text.split(separator: "\n").compactMap { line in
      let words = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      guard words.count > 1, words[0] != "List", words[0] != "*" else { return nil }
      let model = words.first { $0.hasPrefix("model:") }.map {
        String($0.dropFirst(6)).replacingOccurrences(of: "_", with: " ")
      }
      let link =
        words[0].hasPrefix("emulator-")
        ? "Emulador" : words.contains { $0.hasPrefix("usb:") } ? "USB" : "Red"
      return Device(id: words[0], state: words[1], model: model ?? words[0], link: link)
    }
  }
}
let folder = home.appendingPathComponent("Pictures/Mira", isDirectory: true)
func save(_ device: Device, to directory: URL = folder, frame: CGImage? = nil) throws -> URL {
  let data: Data
  if device.apple, let frame {
    guard let png = NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:])
    else { throw Failure.stream }
    data = png
  } else {
    guard let shot = screenshot(device.id) else { throw Failure.stream }
    data = shot
  }
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let date = DateFormatter()
  date.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
  let url = directory.appendingPathComponent(
    device.model.replacingOccurrences(of: "/", with: "-") + " " + date.string(from: Date()) + ".png"
  )
  try data.write(to: url, options: .withoutOverwriting)
  return url
}

enum Rotation {
  static func current(_ dump: String) -> Int? {
    for line in dump.split(separator: "\n") where line.contains("displayId=0,") {
      if let range = line.range(of: "orientation="),
        let digit = line[range.upperBound...].first?.wholeNumberValue, digit < 4
      {
        return digit
      }
    }
    for line in dump.split(separator: "\n") where line.contains("SurfaceOrientation:") {
      if let value = Int(line.split(separator: " ").last ?? ""), (0...3).contains(value) {
        return value
      }
    }
    return nil
  }

  static func apply(to id: String, automatic: Bool) -> String {
    let shell = ["-s", id, "shell"]
    let wm = shell + ["wm", "user-rotation"]
    let failed = "Android no permitió cambiar la rotación"
    if automatic {
      guard output(wm + ["free"]) != nil, output(wm) == "free" else { return failed }
      return "Rotación automática activada"
    }
    func orientation() -> Int? {
      output(shell + ["dumpsys", "input"]).flatMap(current)
    }
    guard let angle = orientation() else { return "No se pudo leer la orientación del dispositivo" }
    let target = (angle + 3) % 4
    guard output(wm + ["lock", String(target)]) != nil else { return failed }
    for _ in 0..<4 {
      usleep(220000)
      if orientation() == target { return "Giro de 90° · ⌘⇧T para volver al modo automático" }
    }
    return output(wm)?.hasPrefix("lock") == true
      ? "Giro bloqueado por Android o la app · ⌘⇧T para modo automático" : failed
  }
}

final class Model: ObservableObject {
  static let shared = Model()
  @Published var list = [Device]()
  @Published var selected: Device?
  @Published var frame: CGImage?
  @Published var mode = ""
  @Published var message = ""
  @Published var busy = false
  @Published var scanning = false
  @Published var issue = ""
  @Published var last: URL?
  @Published private(set) var grid = true
  @Published private(set) var feeds = [String: Feed]()
  @Published private(set) var streamIDs: Set<String>?
  var sources: [Device] {
    list.filter { $0.ready && streamIDs?.contains($0.id) == true }
  }

  func enterStudio() {
    initializedView = true
    streamIDs = Set([selected].compactMap { $0?.ready == true ? $0?.id : nil })
    select(sources.first)
  }

  func toggleSource(_ device: Device) {
    guard var ids = streamIDs, device.ready else { return }
    if !ids.insert(device.id).inserted { ids.remove(device.id) }
    streamIDs = ids
    select(ids.contains(device.id) ? device : sources.first)
  }

  func leaveStudio() {
    streamIDs = nil
    select(selected ?? list.first(where: { $0.ready }) ?? list.first)
  }

  private weak var selectedFeed: Feed?
  private var initializedView = false
  private let jobs = DispatchGroup()
  private var timer: Timer?
  private var awakeTimer: Timer?
  @Published var keepAwake = !UserDefaults.standard.bool(forKey: "allowAndroidSleep") {
    didSet {
      UserDefaults.standard.set(!keepAwake, forKey: "allowAndroidSleep")
      if keepAwake { for feed in feeds.values { feed.beat(wake: true) } }
    }
  }
  func start() {
    AppleScreen.enable()
    let beat = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
      guard let self, self.keepAwake else { return }
      for feed in self.feeds.values { feed.beat(wake: false) }
    }
    RunLoop.main.add(beat, forMode: .common)
    awakeTimer = beat
    scan()
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.scan()
    }
  }
  func scan() {
    guard !scanning else { return }
    scanning = true
    DispatchQueue.global().async {
      let result = output(["devices", "-l"])
      let phones = AppleDevice.devices()
      DispatchQueue.main.async {
        self.scanning = false
        self.issue =
          adb == nil
          ? "Instalá Android Platform Tools para usar ADB."
          : result == nil ? "ADB no responde. Reintentando…" : ""
        let devices = Device.parse(result ?? "") + phones
        guard devices != self.list else { return }
        self.list = devices
        if !self.initializedView && !devices.isEmpty {
          self.grid = devices.count > 1
          self.initializedView = devices.count > 1
        }
        if let ids = self.streamIDs {
          self.streamIDs = ids.intersection(devices.filter { $0.ready }.map(\.id))
          self.select(self.sources.first { $0.id == self.selected?.id } ?? self.sources.first)
          return
        }
        let current = devices.first { $0.id == self.selected?.id }
        let next = current ?? devices.first { $0.ready } ?? devices.first
        self.select(next)
      }
    }
  }
  func select(_ device: Device?) {
    if selected != device { selected = device }
    synchronize()
    updateSelection()
  }

  func toggleGrid() {
    initializedView = true
    grid.toggle()
    synchronize()
    updateSelection()
  }

  func focus(_ device: Device) {
    initializedView = true
    grid = false
    select(device)
  }

  func reconnect() {
    guard let id = selected?.id else { return }
    feeds[id]?.appleInput.stop()
    feeds.removeValue(forKey: id)?.session.stop()
    synchronize()
    updateSelection()
  }

  private func updateSelection() {
    selectedFeed?.onChange = nil
    selectedFeed = selected.flatMap { feeds[$0.id] }
    selectedFeed?.onChange = { [weak self] in self?.refresh() }
    refresh()
  }

  private func refresh() {
    if streamIDs == nil && !grid { frame = selectedFeed?.frame } else if frame != nil { frame = nil }
    let label = selectedFeed?.mode ?? ""
    if mode != label { mode = label }
  }

  private func synchronize() {
    let wanted = streamIDs != nil ? sources : list.filter { $0.ready && (grid || $0 == selected) }
    for (key, feed) in feeds where !wanted.contains(feed.device) {
      feed.appleInput.stop()
      feed.session.stop()
      feeds.removeValue(forKey: key)
    }
    for device in wanted where feeds[device.id] == nil {
      let feed = Feed(device, jobs: jobs)
      feeds[device.id] = feed
      if keepAwake { feed.beat(wake: true) }
    }
  }

  func finish() {
    timer?.invalidate()
    awakeTimer?.invalidate()
    feeds.values.forEach {
      $0.appleInput.stop(waitFor: jobs)
      $0.session.stop()
    }
    _ = jobs.wait(timeout: .now() + 3)
  }
  func notify(_ text: String, url: URL? = nil) {
    last = url
    message = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
      if self.message == text && self.last == url { self.message = "" }
    }
  }
  @Published var rotating = false
  func rotate(automatic: Bool = false) {
    guard let device = selected, device.ready, !rotating else { return }
    rotating = true
    DispatchQueue.global(qos: .userInitiated).async(group: jobs) {
      let result =
        device.apple
        ? (AppleDevice.rotate(device.id)
          ? "Giro solicitado a iOS" : "iOS no admite el giro en este dispositivo o versión")
        : Rotation.apply(to: device.id, automatic: automatic)
      DispatchQueue.main.async {
        self.rotating = false
        if self.selected?.id == device.id { self.notify(result) }
      }
    }
  }
  func capture() {
    guard let device = selected, device.ready, !busy else { return }
    let image = selectedFeed?.frame
    busy = true
    DispatchQueue.global().async(group: jobs) {
      let saved = try? save(device, frame: image)
      DispatchQueue.main.async {
        self.busy = false
        self.notify(
          saved == nil ? "No se pudo guardar el PNG" : "Captura guardada · " + device.model,
          url: saved)
      }
    }
  }
  func openFolder() {
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if !NSWorkspace.shared.open(folder) { notify("No se pudo abrir la carpeta") }
    } catch { notify("Sin acceso a Imágenes/Mira") }
  }
}

final class Feed: ObservableObject {
  let device: Device
  let session: Stream
  let appleInput: AppleInput
  @Published var frame: CGImage?
  @Published var mode = ""
  var onChange: (() -> Void)?
  private var sendingActivity = false
  // KEYCODE_UNKNOWN has no assigned navigation or text action. Keep the
  // session active without writing system settings or dismissing keyguard.
  func beat(wake: Bool) {
    guard !device.apple, session.active, !sendingActivity else { return }
    sendingActivity = true
    let args = ["-s", device.id, "shell", "input", "keyevent"] + (wake ? ["224", "0"] : ["0"])
    DispatchQueue.global(qos: .utility).async { [weak self] in
      guard let self, self.session.active else { return }
      _ = run(args)
      DispatchQueue.main.async { self.sendingActivity = false }
    }
  }
  init(_ device: Device, jobs: DispatchGroup) {
    self.device = device
    self.appleInput = AppleInput(device)
    let session = Stream(device.id)
    self.session = session
    DispatchQueue.global(qos: .userInitiated).async(group: jobs) {
      func display(_ image: CGImage?, _ label: String) {
        DispatchQueue.main.async {
          guard session.active else { return }
          self.frame = image
          if self.mode != label { self.mode = label }
          self.onChange?()
        }
      }
      while session.active {
        do {
          if device.apple {
            try AppleScreen { display($0, "En vivo") }.play(device, session: session)
            return
          }
          try session.play { display($0, "En vivo") }
          return
        } catch {}
        // Keep the other feeds running while a USB screen wakes or reconnects.
        let retryUSB = device.apple && device.link.contains("USB")
        let retryAt = ProcessInfo.processInfo.systemUptime + 5
        while session.active {
          autoreleasepool {
            if let data = screenshot(device.id),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(source, 0, nil)
            {
              display(img, device.apple ? "Vista iOS" : "Vista lenta")
            } else {
              display(nil, "Sin señal")
            }
          }
          if retryUSB && ProcessInfo.processInfo.systemUptime >= retryAt { break }
          usleep(450000)
        }
      }
    }
  }
}
