import SwiftUI

struct Device: Identifiable, Equatable {
  let id: String, state: String, model: String, link: String
  var ready: Bool { state == "device" }
  var hint: String {
    switch state {
    case "unauthorized": return "Desbloqueá el dispositivo y aceptá la depuración USB."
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
func save(_ device: Device, to directory: URL = folder) throws -> URL {
  guard let data = screenshot(device.id) else { throw Failure.stream }
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let date = DateFormatter()
  date.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
  let url = directory.appendingPathComponent(
    device.model.replacingOccurrences(of: "/", with: "-") + " " + date.string(from: Date()) + ".png"
  )
  try data.write(to: url, options: .withoutOverwriting)
  return url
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
  private var stream: Stream?
  private let jobs = DispatchGroup()
  private var timer: Timer?
  func start() {
    scan()
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.scan()
    }
  }
  func scan() {
    guard !scanning else { return }
    scanning = true
    DispatchQueue.global().async {
      let result = output(["devices", "-l"])
      DispatchQueue.main.async {
        self.scanning = false
        self.issue =
          adb == nil
          ? "Instalá Android Platform Tools para usar ADB."
          : result == nil ? "ADB no responde. Reintentando…" : ""
        let devices = Device.parse(result ?? "")
        if devices != self.list { self.list = devices }
        let current = devices.first { $0.id == self.selected?.id }
        let next = current ?? devices.first { $0.ready } ?? devices.first
        if next != self.selected { self.select(next) }
      }
    }
  }
  func select(_ device: Device?) {
    stream?.stop()
    selected = device
    frame = nil
    mode = ""
    guard let device, device.ready else { return }
    let session = Stream(device.id)
    stream = session
    DispatchQueue.global(qos: .userInitiated).async(group: jobs) {
      func display(_ image: CGImage?, _ label: String) {
        DispatchQueue.main.async {
          guard session.active else { return }
          self.frame = image
          if self.mode != label { self.mode = label }
        }
      }
      do { try session.play { display($0, "En vivo") } } catch {
        while session.active {
          autoreleasepool {
            if let data = screenshot(device.id),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(source, 0, nil)
            {
              display(img, "Vista lenta")
            } else {
              display(nil, "Sin señal")
            }
          }
          usleep(450000)
        }
      }
    }
  }
  func finish() {
    timer?.invalidate()
    stream?.stop()
    _ = jobs.wait(timeout: .now() + 2)
  }
  func notify(_ text: String, url: URL? = nil) {
    last = url
    message = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
      if self.message == text && self.last == url { self.message = "" }
    }
  }
  func capture() {
    guard let device = selected, device.ready, !busy else { return }
    busy = true
    DispatchQueue.global().async(group: jobs) {
      let saved = try? save(device)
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
