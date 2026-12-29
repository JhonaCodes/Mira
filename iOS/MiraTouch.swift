import Darwin
import XCTest

// Test-only endpoint, loopback only. Each connection carries exactly one
// normalized gesture and must present the current Xcode session credential.
final class MiraTouch: XCTestCase {
  @MainActor func testUSB() throws {
    guard let secret = ProcessInfo.processInfo.environment["MIRA_SESSION"], secret.count >= 32
    else {
      throw XCTSkip("Start this test from Mira.")
    }
    let listener = socket(AF_INET, SOCK_STREAM, 0)
    guard listener >= 0 else { return XCTFail("Socket unavailable") }
    defer { close(listener) }
    var option: Int32 = 1
    setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &option, 4)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = UInt16(43219).bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let result = withUnsafePointer(to: &addr) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard result == 0, Darwin.listen(listener, 4) == 0 else {
      return XCTFail("USB endpoint unavailable")
    }
    let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var deadline = ProcessInfo.processInfo.systemUptime + 35
    while ProcessInfo.processInfo.systemUptime < deadline {
      var event = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
      guard poll(&event, 1, 250) > 0 else { continue }
      let client = accept(listener, nil, nil)
      guard client >= 0 else { continue }
      defer { close(client) }
      setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &option, 4)
      var timeout = timeval(tv_sec: 1, tv_usec: 0)
      setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
      var bytes = [UInt8]()
      var byte: UInt8 = 0
      while bytes.count < 256 && recv(client, &byte, 1, 0) == 1 && byte != 10 { bytes.append(byte) }
      guard byte == 10, let text = String(bytes: bytes, encoding: .utf8) else { continue }
      let fields = text.split(separator: " ")
      guard fields.count >= 2, fields[0] == secret else { continue }
      deadline = ProcessInfo.processInfo.systemUptime + 20
      switch fields[1] {
      case "ping": break
      case "stop": return
      case "home": XCUIDevice.shared.press(.home)
      case "gesture":
        let values = fields.dropFirst(2).compactMap { Double($0) }
        guard values.count == 5, values.prefix(4).allSatisfy({ (0...1).contains($0) }),
          (0...5).contains(values[4])
        else { continue }
        let start = system.coordinate(withNormalizedOffset: CGVector(dx: values[0], dy: values[1]))
        if abs(values[0] - values[2]) + abs(values[1] - values[3]) > 0.012 {
          let end = system.coordinate(withNormalizedOffset: CGVector(dx: values[2], dy: values[3]))
          start.press(forDuration: 0.04, thenDragTo: end)
        } else if values[4] >= 0.45 {
          start.press(forDuration: values[4])
        } else {
          start.tap()
        }
      default: continue
      }
      var ack: UInt8 = 1
      _ = Darwin.send(client, &ack, 1, 0)
    }
  }
}
