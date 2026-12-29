import Darwin
import SwiftUI

extension Data {
  fileprivate mutating func put<T: FixedWidthInteger>(_ value: T) {
    var number = value.bigEndian
    Swift.withUnsafeBytes(of: &number) { append(contentsOf: $0) }
  }
}

// One control channel per video session. Android scales video coordinates
// to the actual display, including rotation and downsampling.
final class Control {
  private let queue = DispatchQueue(label: "mira.input", qos: .userInteractive)
  private var socketFD: Int32 = -1
  private let serial: String
  init(_ serial: String) { self.serial = serial }
  func attach(_ fd: Int32) {
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, 4)
    var timeout = timeval(tv_sec: 0, tv_usec: 250000)
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    queue.sync { socketFD = fd }
  }
  func detach() { queue.sync { socketFD = -1 } }
  private func sendMessage(_ data: Data, fallback: [String]? = nil) {
    queue.async {
      if self.socketFD < 0 {
        if let fallback, run(["-s", self.serial, "shell", "input"] + fallback) == nil {
          self.failed()
        }
        return
      }
      data.withUnsafeBytes { raw in
        var cursor = 0
        while cursor < raw.count {
          let count = Darwin.send(self.socketFD, raw.baseAddress! + cursor, raw.count - cursor, 0)
          if count <= 0 {
            self.socketFD = -1
            self.failed()
            return
          }
          cursor += count
        }
      }
    }
  }
  private func failed() {
    DispatchQueue.main.async {
      Model.shared.notify("No se pudo enviar el control. Reconectá con ⌘R.")
    }
  }
  func key(_ code: UInt32) {
    var packet = Data()
    for action: UInt8 in [0, 1] {
      packet.append(0)
      packet.append(action)
      packet.put(code)
      packet.put(UInt32(0))
      packet.put(UInt32(0))
    }
    sendMessage(packet, fallback: ["keyevent", String(code)])
  }
  func text(_ string: String) {
    guard !string.isEmpty, string.utf8.count <= 300 else { return }
    var packet = Data([1])
    packet.put(UInt32(string.utf8.count))
    packet.append(contentsOf: string.utf8)
    sendMessage(packet)
  }
  func touch(_ action: UInt8, _ point: ScreenPoint) {
    var packet = Data([2, action])
    packet.put(Int64(-2))
    point.write(&packet)
    packet.put(action == 1 || action == 3 ? UInt16.zero : UInt16.max)
    packet.put(UInt32.zero)
    packet.put(UInt32.zero)
    sendMessage(packet)
  }
  func scroll(_ point: ScreenPoint, x: CGFloat, y: CGFloat) {
    var packet = Data([3])
    point.write(&packet)
    for delta in [x, y] { packet.put(Int16(max(-32768, min(32767, delta * 2048)))) }
    packet.put(UInt32.zero)
    sendMessage(packet)
  }
  func fallback(_ start: ScreenPoint, _ end: ScreenPoint, ms: Int) {
    var args = ["tap", String(start.x), String(start.y)]
    if ms > 350 || abs(start.x - end.x) + abs(start.y - end.y) > 5 {
      args = [
        "swipe", String(start.x), String(start.y), String(end.x), String(end.y),
        String(max(60, min(6000, ms))),
      ]
    }
    sendMessage(Data(), fallback: args)
  }
}

struct ScreenPoint {
  let x: Int, y: Int, width: Int, height: Int
  init(_ point: CGPoint, in bounds: CGRect, width: Int, height: Int) {
    self.width = width
    self.height = height
    x = max(0, min(width - 1, Int((point.x - bounds.minX) * CGFloat(width) / max(bounds.width, 1))))
    y = max(
      0, min(height - 1, Int((point.y - bounds.minY) * CGFloat(height) / max(bounds.height, 1))))
  }
  func write(_ packet: inout Data) {
    packet.put(UInt32(x))
    packet.put(UInt32(y))
    packet.put(UInt16(width))
    packet.put(UInt16(height))
  }
}

struct TouchSurface: NSViewRepresentable {
  let feed: Feed
  let frame: CGImage
  let model: Model
  func makeNSView(context: Context) -> TouchView { TouchView() }
  func updateNSView(_ view: TouchView, context: Context) {
    if view.feed !== feed || view.width != frame.width || view.height != frame.height {
      view.cancelTouch()
    }
    view.feed = feed
    view.model = model
    view.width = frame.width
    view.height = frame.height
  }
  static func dismantleNSView(_ view: TouchView, coordinator: ()) { view.cancelTouch() }
}

final class TouchView: NSView {
  weak var feed: Feed?
  weak var model: Model?
  var width = 0, height = 0
  private var down: (point: ScreenPoint, time: TimeInterval, live: Bool)?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { feed?.device.apple == false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  private func point(_ event: NSEvent) -> ScreenPoint {
    ScreenPoint(
      convert(event.locationInWindow, from: nil), in: bounds, width: width, height: height)
  }
  private func activate() -> Bool {
    guard let feed, feed.session.active, let model else { return false }
    if model.selected != feed.device { model.select(feed.device) }
    if feed.device.apple {
      if feed.appleInput.state == .ready { return true }
      if feed.appleInput.state == .idle { feed.appleInput.toggle() }
      model.notify("Conectando MiraTouch. Esperá el indicador de control activo.")
      return false
    }
    window?.makeFirstResponder(self)
    return true
  }
  override func mouseDown(with event: NSEvent) {
    guard activate(), let feed else { return }
    let p = point(event)
    down = (p, event.timestamp, !feed.device.apple && feed.mode == "En vivo")
    if down?.live == true { feed.session.control.touch(0, p) }
  }
  override func mouseDragged(with event: NSEvent) {
    if down?.live == true { feed?.session.control.touch(2, point(event)) }
  }
  override func mouseUp(with event: NSEvent) {
    guard let down else { return }
    self.down = nil
    if let feed, feed.device.apple {
      feed.appleInput.gesture(down.point, point(event), seconds: event.timestamp - down.time)
    } else if down.live {
      feed?.session.control.touch(1, point(event))
    } else {
      feed?.session.control.fallback(
        down.point, point(event), ms: Int((event.timestamp - down.time) * 1000))
    }
  }
  func cancelTouch() {
    if let down, down.live { feed?.session.control.touch(3, down.point) }
    down = nil
  }
  override func rightMouseDown(with event: NSEvent) {
    if activate(), let feed {
      if feed.device.apple { feed.appleInput.perform("home") } else { feed.session.control.key(4) }
    }
  }
  override func scrollWheel(with event: NSEvent) {
    guard feed?.device.apple == false, feed?.mode == "En vivo" else { return }
    let divisor: CGFloat = event.hasPreciseScrollingDeltas ? 35 : 1
    feed?.session.control.scroll(
      point(event), x: event.scrollingDeltaX / divisor, y: event.scrollingDeltaY / divisor)
  }
  override func keyDown(with event: NSEvent) {
    guard let feed, feed.session.active, model?.selected == feed.device, !feed.device.apple,
      feed.mode == "En vivo",
      event.modifierFlags.intersection([.command, .control]).isEmpty
    else {
      super.keyDown(with: event)
      return
    }
    let codes: [UInt16: UInt32] = [
      36: 66, 51: 67, 53: 4, 48: 61, 123: 21, 124: 22, 125: 20, 126: 19, 117: 112,
    ]
    if let code = codes[event.keyCode] {
      feed.session.control.key(code)
    } else if let value = event.characters, !event.modifierFlags.contains(.function) {
      feed.session.control.text(value)
    }
  }
}

struct DeviceBar: View {
  let feed: Feed
  let model: Model
  func control(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
    Button {
      guard feed.session.active else { return }
      if model.selected != feed.device { model.select(feed.device) }
      action()
    } label: {
      Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(
        maxWidth: .infinity, maxHeight: .infinity
      ).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(.white.opacity(0.88))
      .accessibilityLabel(title + " · " + feed.device.model).help(title + " · " + feed.device.model)
  }
  var body: some View {
    HStack(spacing: 0) {
      if feed.device.apple {
        control("Girar", "rotate.right") { model.rotate() }
        control("Capturar", "camera") { model.capture() }
        control(
          model.grid ? "Ampliar" : "Cuadrícula",
          model.grid ? "arrow.up.left.and.arrow.down.right" : "square.grid.2x2"
        ) { model.toggleGrid() }
      } else {
        control("Atrás", "chevron.left") { feed.session.control.key(4) }
        control("Inicio", "circle") { feed.session.control.key(3) }
        control("Recientes", "square") { feed.session.control.key(187) }
      }
    }.frame(maxWidth: 320).frame(height: 36).background(panel, in: Capsule())
  }
}
