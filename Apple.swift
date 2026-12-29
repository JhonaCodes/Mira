import AVFoundation
import AppKit
import CoreMediaIO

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
      let type = legacy?["transportType"] as? String ?? connection?["transportType"] as? String
      guard let hw = properties?["hardware"] as? Dict ?? row["hardwareProperties"] as? Dict,
        let family = hw["deviceType"] as? String, ["iPhone", "iPad"].contains(family),
        let identifier = row["identifier"] as? String,
        !["unavailable", "offline", "unknown"].contains(state),
        state != "disconnected" || type == "wired"
      else { return nil }
      let paired =
        (legacy?["pairingState"] as? String ?? connection?["pairingState"] as? String) != "unpaired"
      let name =
        (row["deviceProperties"] as? Dict)?["name"] as? String ?? (properties?["state"] as? Dict)?[
          "name"] as? String
      return Device(
        id: "ios:" + identifier, state: paired ? "device" : "unauthorized",
        model: hw["marketingName"] as? String ?? family,
        link: type == "wired" ? "iOS · USB" : "iOS", udid: hw["udid"] as? String, sourceName: name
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

// Request only the multiplexed screen feed, never a Continuity Camera input.
final class AppleScreen: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  private let context = CIContext(options: [.cacheIntermediates: false])
  private let queue = DispatchQueue(label: "mira.usb.screen", qos: .userInitiated)
  private let firstFrame = DispatchSemaphore(value: 0)
  private let show: (CGImage) -> Void
  private var last: TimeInterval = 0
  init(show: @escaping (CGImage) -> Void) { self.show = show }

  static func enable() {
    var address = CMIOObjectPropertyAddress(
      mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
      mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    var enabled: UInt32 = 1
    _ = CMIOObjectSetPropertyData(
      CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, 4, &enabled)
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    let now = ProcessInfo.processInfo.systemUptime
    guard now - last >= 0.029, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
    autoreleasepool {
      let ci = CIImage(cvPixelBuffer: buffer)
      guard let image = context.createCGImage(ci, from: ci.extent) else { return }
      show(image)
      if last == 0 { firstFrame.signal() }
      last = now
    }
  }

  func play(_ device: Device, session: Stream) throws {
    guard device.link.contains("USB") else { throw Failure.stream }
    let discovery = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
    for _ in 0..<30 {
      if !session.active { return }
      let matching = discovery.devices.filter {
        $0.localizedName == device.sourceName && $0.modelID == "iOS Device"
      }
      guard matching.count == 1, let screen = matching.first else {
        usleep(100000)
        continue
      }
      let capture = AVCaptureSession()
      let input = try AVCaptureDeviceInput(device: screen)
      guard capture.canAddInput(input) else { throw Failure.stream }
      capture.addInput(input)
      let output = AVCaptureVideoDataOutput()
      output.alwaysDiscardsLateVideoFrames = true
      output.setSampleBufferDelegate(self, queue: queue)
      guard capture.canAddOutput(output) else { throw Failure.stream }
      capture.addOutput(output)
      capture.startRunning()
      defer {
        output.setSampleBufferDelegate(nil, queue: nil)
        capture.stopRunning()
      }
      for _ in 0..<80 {
        guard session.active else { return }
        if firstFrame.wait(timeout: .now() + 0.1) == .success {
          while session.active && screen.isConnected && capture.isRunning { usleep(100000) }
          if session.active { throw Failure.stream }
          return
        }
      }
      throw Failure.stream
    }
    throw Failure.stream
  }
}
