import AppKit

let dir = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let s = CGFloat(n) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)
    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat) -> NSBezierPath {
      NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let dark = NSColor(srgbRed: 0.04, green: 0.09, blue: 0.14, alpha: 1)
    let bright = NSColor(srgbRed: 0.38, green: 0.99, blue: 0.79, alpha: 1)
    NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.28, blue: 0.33, alpha: 1), ending: dark)!
      .draw(in: rect(76, 76, 872, 872, 200), angle: -80)
    let rim = rect(82, 82, 860, 860, 195)
    NSColor.white.withAlphaComponent(0.17).setStroke()
    rim.lineWidth = 8
    rim.stroke()
    let back = rect(228, 382, 496, 326, 68)
    bright.setStroke()
    back.lineWidth = 48
    back.stroke()
    let phone = rect(518, 218, 284, 478, 66)
    dark.setStroke()
    phone.lineWidth = 58
    phone.stroke()
    NSGradient(starting: bright, ending: NSColor(srgbRed: 0.06, green: 0.70, blue: 0.79, alpha: 1))!
      .draw(in: phone, angle: -65)
    dark.setFill()
    rect(615, 643, 90, 22, 11).fill()
    rect(605, 247, 110, 14, 7).fill()
    let eye = NSBezierPath()
    eye.move(to: NSPoint(x: 551, y: 457))
    eye.curve(
      to: NSPoint(x: 769, y: 457), controlPoint1: NSPoint(x: 615, y: 555),
      controlPoint2: NSPoint(x: 705, y: 555))
    eye.curve(
      to: NSPoint(x: 551, y: 457), controlPoint1: NSPoint(x: 705, y: 359),
      controlPoint2: NSPoint(x: 615, y: 359))
    eye.fill()
    bright.setFill()
    NSBezierPath(ovalIn: NSRect(x: 620, y: 417, width: 80, height: 80)).fill()
    dark.setFill()
    NSBezierPath(ovalIn: NSRect(x: 640, y: 437, width: 40, height: 40)).fill()
    NSGraphicsContext.current = nil
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: dir + "/" + name))
  }
}
