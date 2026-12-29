import CryptoKit
import Darwin
import SwiftUI

// All I/O stays on a serial queue. Never replay clicks made before startup.
final class AppleInput: ObservableObject {
  enum State { case idle, starting, ready }
  @Published private(set) var state: State = .idle
  private let queue = DispatchQueue(label: "mira.apple.touch", qos: .userInitiated)
  private var session: AppleSession?
  private var timer: Timer?
  private let device: Device
  private var generation = UUID()
  private var pending = false
  init(_ device: Device) { self.device = device }
  deinit {
    timer?.invalidate()
    if let session { queue.async { session.stop() } }
  }

  func toggle() {
    if state != .idle {
      stop()
      return
    }
    guard let udid = device.udid, device.link.contains("USB") else {
      Model.shared.notify("Conectá el iPhone por USB y desbloquealo.")
      return
    }
    let new = AppleSession(udid)
    let id = UUID()
    generation = id
    state = .starting
    session = new
    queue.async { [weak self] in
      do {
        try new.launch()
        for _ in 0..<90 {
          guard new.running else { break }
          if new.request("ping") {
            DispatchQueue.main.async {
              guard let self, self.generation == id else { return }
              self.state = .ready
              self.timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) {
                [weak self] _ in self?.ping()
              }
              Model.shared.notify("Control iOS listo · Hacé clic en la pantalla")
            }
            return
          }
          usleep(500000)
        }
        throw Failure.stream
      } catch {
        let message =
          (error as? AppleSession.Problem)?.message
          ?? "Revisá el desbloqueo y la automatización de la interfaz en iOS."
        new.stop()
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          self.stop()
          Model.shared.notify(message)
        }
      }
    }
  }

  func stop(waitFor group: DispatchGroup? = nil) {
    generation = UUID()
    state = .idle
    pending = false
    timer?.invalidate()
    timer = nil
    if let session {
      session.cancel()
      group?.enter()
      queue.async {
        session.stop { group?.leave() }
      }
    }
    session = nil
  }
  private func ping() {
    guard state == .ready, let session, !pending else { return }
    let id = generation
    queue.async { [weak self] in
      if !session.running || !session.request("ping") {
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          self.stop()
          Model.shared.notify("Se cerró el control iOS. Volvé a activarlo.")
        }
      }
    }
  }
  func perform(_ instruction: String) {
    guard state == .ready, let session, !pending else { return }
    pending = true
    let id = generation
    queue.async { [weak self] in
      let ok = session.running && session.request(instruction)
      DispatchQueue.main.async {
        guard let self, self.generation == id else { return }
        self.pending = false
        if !ok {
          self.stop()
          Model.shared.notify("iOS no confirmó el gesto. Volvé a activar el control.")
        }
      }
    }
  }
  func gesture(_ a: ScreenPoint, _ b: ScreenPoint, seconds: Double) {
    let values = [
      Double(a.x) / Double(a.width), Double(a.y) / Double(a.height), Double(b.x) / Double(b.width),
      Double(b.y) / Double(b.height), max(0, min(5, seconds)),
    ]
    perform("gesture " + values.map { String($0) }.joined(separator: " "))
  }
}

private final class AppleSession {
  struct Problem: Error { let message: String }
  let udid: String
  let secret = UUID().uuidString + UUID().uuidString
  let port = UInt16.random(in: 49152...65534)
  let proxy = Process(), runner = Process()
  let lock = NSLock()
  var cancelled = false
  var closed = false
  var config: URL?
  let temp = FileManager.default.temporaryDirectory.appendingPathComponent(
    "mira-" + UUID().uuidString)
  init(_ udid: String) { self.udid = udid }
  var running: Bool { !lock.withLock { cancelled } && proxy.isRunning && runner.isRunning }
  func cancel() { lock.withLock { cancelled = true } }
  func launch() throws {
    let hash = SHA256.hash(data: Data(udid.utf8)).map { String(format: "%02x", $0) }.joined()
    let root = home.appendingPathComponent("Library/Application Support/Mira/Touch/" + hash)
    guard
      let plist = NSMutableDictionary(
        contentsOf: root.appendingPathComponent("MiraTouch.xctestrun")),
      var target = plist["MiraTouch"] as? [String: Any]
    else {
      throw Problem(message: "Falta preparar MiraTouch con el perfil de desarrollo de este iPhone.")
    }
    guard let binary = locate(["/opt/homebrew/bin/iproxy", "/usr/local/bin/iproxy"]) else {
      throw Problem(message: "Falta iproxy para la conexión USB.")
    }
    var env = target["EnvironmentVariables"] as? [String: String] ?? [:]
    env["MIRA_SESSION"] = secret
    target["EnvironmentVariables"] = env
    target["SystemAttachmentLifetime"] = "deleteOnSuccess"
    plist["MiraTouch"] = target
    let file = root.appendingPathComponent(UUID().uuidString + ".xctestrun")
    config = file
    try FileManager.default.createDirectory(
      at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try plist.write(to: file)
    for p in [proxy, runner] {
      p.standardOutput = FileHandle.nullDevice
      p.standardError = FileHandle.nullDevice
    }
    proxy.executableURL = URL(fileURLWithPath: binary)
    proxy.arguments = ["-u", udid, "-s", "127.0.0.1", "\(port):43219"]
    try proxy.run()
    runner.executableURL = URL(fileURLWithPath: "/usr/bin/xcodebuild")
    runner.arguments = [
      "test-without-building", "-xctestrun", file.path, "-destination", "id=" + udid,
      "-derivedDataPath", temp.path, "-parallel-testing-enabled", "NO", "-test-timeouts-enabled",
      "NO", "-collect-test-diagnostics", "never",
    ]
    try runner.run()
  }
  func request(_ payload: String) -> Bool {
    guard proxy.isRunning else { return false }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    var timeout = timeval(tv_sec: payload == "ping" ? 2 : 8, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    addr.sin_port = port.bigEndian
    guard
      withUnsafePointer(
        to: &addr,
        { p in
          p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
          }
        }) == 0
    else { return false }
    let bytes = Array((secret + " " + payload + "\n").utf8)
    guard bytes.withUnsafeBytes({ Darwin.send(fd, $0.baseAddress, bytes.count, 0) }) == bytes.count
    else { return false }
    if payload == "stop" { return true }
    var ack: UInt8 = 0
    return recv(fd, &ack, 1, 0) == 1 && ack == 1
  }
  func stop(completion: @escaping () -> Void = {}) {
    guard !closed else {
      completion()
      return
    }
    closed = true
    if runner.isRunning { _ = request("stop") }
    if let config { try? FileManager.default.removeItem(at: config) }
    usleep(120000)
    if proxy.isRunning { proxy.terminate() }
    let process = runner
    let directory = temp
    DispatchQueue.global().async {
      for _ in 0..<30 where process.isRunning { usleep(100000) }
      if process.isRunning { process.interrupt() }
      for _ in 0..<30 where process.isRunning { usleep(100000) }
      if process.isRunning { process.terminate() }
      try? FileManager.default.removeItem(at: directory)
      completion()
    }
  }
}

struct AppleInputButton: View {
  @ObservedObject var input: AppleInput
  var body: some View {
    Button {
      input.toggle()
    } label: {
      Label(
        input.state == .ready
          ? "Control iOS activo"
          : input.state == .starting ? "Conectando iOS…" : "Activar control iOS",
        systemImage: "hand.tap"
      )
      .foregroundStyle(input.state == .idle ? Color.white : mint)
      .frame(maxWidth: .infinity, alignment: .leading).padding(9)
      .background(mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
    }.help(input.state == .idle ? "Iniciar MiraTouch por USB" : "Detener el control del iPhone")
  }
}
