import AVFoundation
import AppKit
import VideoToolbox

let home = FileManager.default.homeDirectoryForCurrentUser
func locate(_ paths: [String]) -> String? {
  paths.first { FileManager.default.fileExists(atPath: $0) }
}
let adb = locate([
  "/opt/homebrew/bin/adb", home.path + "/Library/Android/sdk/platform-tools/adb",
  "/usr/local/bin/adb",
])
let server = locate([
  "/opt/homebrew/share/scrcpy/scrcpy-server", "/usr/local/share/scrcpy/scrcpy-server",
])
func process(_ args: [String]) -> Process {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: adb ?? "/missing/adb")
  p.arguments = args
  // Process normalizes arguments to decomposed Unicode on macOS. Rebuild
  // non-ASCII arguments from octal bytes to preserve exact Android paths.
  if let adb, args.contains(where: { !$0.utf8.allSatisfy { $0 < 128 } }) {
    var encoded = [adb]
    var script = ""
    var invocation = "exec \"$1\""
    for (index, arg) in args.enumerated() {
      if arg.utf8.allSatisfy({ $0 < 128 }) {
        encoded.append(arg)
        invocation += " \"$" + "{\(encoded.count)}\""
      } else {
        let bytes = arg.utf8.map { String(format: "\\%03o", Int($0)) }.joined()
        script += "a\(index)=$(printf '\(bytes)_')\n"
        invocation += " \"$" + "{a\(index)%_}\""
      }
    }
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", script + invocation, "mira"] + encoded
  }
  p.standardError = FileHandle.nullDevice
  p.standardOutput = FileHandle.nullDevice
  return p
}
func run(_ args: [String], executable: String? = nil) -> Data? {
  let p = process(args)
  if let executable { p.executableURL = URL(fileURLWithPath: executable) }
  let pipe = Pipe()
  p.standardOutput = pipe
  do { try p.run() } catch { return nil }
  DispatchQueue.global().asyncAfter(deadline: .now() + 12) { [weak p] in
    if let p, p.isRunning { p.terminate() }
  }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return p.terminationStatus == 0 ? data : nil
}
func output(_ args: [String]) -> String? {
  run(args).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(
    in: .whitespacesAndNewlines)
}
func screenshot(_ id: String) -> Data? {
  guard
    let data = id.hasPrefix("ios:")
      ? AppleDevice.capture(id) : run(["-s", id, "exec-out", "screencap", "-p"]),
    data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
    CGImageSourceCreateWithData(data as CFData, nil).flatMap({
      CGImageSourceCreateImageAtIndex($0, 0, nil)
    }) != nil
  else { return nil }
  return data
}

func units(_ bytes: [UInt8]) -> [[UInt8]] {
  var result = [[UInt8]]()
  var start: Int?
  var zeros = 0
  for (i, b) in bytes.enumerated() {
    if b == 1 && zeros >= 2 {
      if let start, i - zeros > start { result.append(Array(bytes[start..<(i - zeros)])) }
      start = i + 1
    }
    zeros = b == 0 ? zeros + 1 : 0
  }
  if let start, start < bytes.count { result.append(Array(bytes[start...])) }
  return result
}
enum Failure: Error { case stream }
final class Decoder {
  let context = CIContext(options: [.cacheIntermediates: false])
  var session: VTDecompressionSession?
  var format: CMVideoFormatDescription?
  var sps = [UInt8](), pps = [UInt8]()
  deinit { if let session { VTDecompressionSessionInvalidate(session) } }
  func configure() throws {
    if let session { VTDecompressionSessionInvalidate(session) }
    session = nil
    let status = sps.withUnsafeBufferPointer { a in
      pps.withUnsafeBufferPointer { b in
        CMVideoFormatDescriptionCreateFromH264ParameterSets(
          allocator: nil, parameterSetCount: 2,
          parameterSetPointers: [a.baseAddress!, b.baseAddress!],
          parameterSetSizes: [a.count, b.count], nalUnitHeaderLength: 4,
          formatDescriptionOut: &format)
      }
    }
    guard status == 0, let format,
      VTDecompressionSessionCreate(
        allocator: nil, formatDescription: format, decoderSpecification: nil,
        imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &session) == 0
    else { throw Failure.stream }
  }
  func decode(_ bytes: [UInt8]) throws -> CGImage? {
    var packet = Data()
    var changed = false
    for unit in units(bytes) {
      switch unit[0] & 31 {
      case 7:
        changed = changed || sps != unit
        sps = unit
      case 8:
        changed = changed || pps != unit
        pps = unit
      default:
        var n = UInt32(unit.count).bigEndian
        withUnsafeBytes(of: &n) { packet.append(contentsOf: $0) }
        packet.append(contentsOf: unit)
      }
    }
    if changed && !sps.isEmpty && !pps.isEmpty { try configure() }
    guard !packet.isEmpty, let session, let format else { return nil }
    var block: CMBlockBuffer?
    var sample: CMSampleBuffer?
    guard
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: packet.count, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: packet.count, flags: 0,
        blockBufferOut: &block) == 0, let block,
      packet.withUnsafeBytes({
        CMBlockBufferReplaceDataBytes(
          with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: $0.count)
      }) == 0,
      CMSampleBufferCreateReady(
        allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
        sampleSizeArray: [packet.count], sampleBufferOut: &sample) == 0, let sample
    else { throw Failure.stream }
    var pixel: CVPixelBuffer?
    let status = VTDecompressionSessionDecodeFrame(
      session, sampleBuffer: sample, flags: [], infoFlagsOut: nil
    ) { _, _, buffer, _, _ in pixel = buffer }
    guard status == 0, let pixel else { throw Failure.stream }
    let ci = CIImage(cvPixelBuffer: pixel)
    return context.createCGImage(ci, from: ci.extent)
  }
}

final class Stream {
  let id: String
  private let lock = NSLock()
  private var stopped = false
  var active: Bool { lock.withLock { !stopped } }
  let control: Control
  init(_ id: String) {
    self.id = id
    control = Control(id)
  }
  func stop() { lock.withLock { stopped = true } }
  func read(_ fd: Int32, _ count: Int) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: count)
    var offset = 0
    var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    while offset < count {
      guard active else { throw Failure.stream }
      let ready = poll(&event, 1, 150)
      if ready == 0 { continue }
      guard ready > 0 else { throw Failure.stream }
      let n = data.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + offset, count - offset, 0) }
      guard n > 0 else { throw Failure.stream }
      offset += n
    }
    return data
  }
  func play(_ show: (CGImage) -> Void) throws {
    let tag = String(format: "%08x", Int.random(in: 1...0x7fff_ffff))
    let path = "/data/local/tmp/mira-\(tag).jar"
    let prefix = ["-s", id]
    guard let server, active, run(prefix + ["push", server, path]) != nil else {
      throw Failure.stream
    }
    defer { _ = run(prefix + ["shell", "rm", "-f", path]) }
    guard active, let port = output(prefix + ["forward", "tcp:0", "localabstract:scrcpy_" + tag]),
      let number = UInt16(port)
    else { throw Failure.stream }
    defer { _ = run(prefix + ["forward", "--remove", "tcp:" + port]) }
    let p = process(
      prefix + [
        "shell", "CLASSPATH=" + path, "app_process", "/", "com.genymobile.scrcpy.Server", "4.1",
        "scid=" + tag, "tunnel_forward=true", "audio=false", "control=true",
        "clipboard_autosync=false", "power_on=false",
        "send_device_meta=false", "send_stream_meta=false", "send_dummy_byte=true",
        "cleanup=false", "max_fps=30", "max_size=1600",
      ])
    try p.run()
    defer { if p.isRunning { p.terminate() } }
    let decoder = Decoder()
    for _ in 0..<40 {
      guard active, p.isRunning else { throw Failure.stream }
      usleep(100000)
      let fd = socket(AF_INET, SOCK_STREAM, 0)
      guard fd >= 0 else { throw Failure.stream }
      defer { close(fd) }
      var addr = sockaddr_in()
      addr.sin_family = sa_family_t(AF_INET)
      addr.sin_port = number.bigEndian
      addr.sin_addr.s_addr = inet_addr("127.0.0.1")
      guard
        withUnsafePointer(
          to: &addr,
          { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
              Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
          }) == 0
      else { continue }
      guard (try? read(fd, 1)) == [0] else { continue }
      let channel = socket(AF_INET, SOCK_STREAM, 0)
      guard channel >= 0 else { throw Failure.stream }
      defer {
        control.detach()
        close(channel)
      }
      guard
        withUnsafePointer(
          to: &addr,
          { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
              Darwin.connect(channel, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
          }) == 0
      else { throw Failure.stream }
      control.attach(channel)
      var header = try read(fd, 12)
      while active {
        let n = header.suffix(4).reduce(0) { $0 * 256 + Int($1) }
        guard n > 0 && n < 16_000_000 else { throw Failure.stream }
        try autoreleasepool {
          if let frame = try decoder.decode(read(fd, n)) { show(frame) }
        }
        header = try read(fd, 12)
      }
      return
    }
    throw Failure.stream
  }
}
