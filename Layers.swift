import AVFoundation
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

struct Placement {
  var anchor: CGPoint?
  var scale: CGFloat = 1

  func rect(stage: CGSize, base: CGRect) -> CGRect {
    let w = min(stage.width, base.width * scale)
    let h = min(stage.height, base.height * scale)
    let x = max(0, stage.width - w)
    let y = max(0, stage.height - h)
    return CGRect(
      x: anchor.map { x * $0.x } ?? min(x, max(0, base.midX - w / 2)),
      y: anchor.map { y * $0.y } ?? min(y, max(0, base.midY - h / 2)),
      width: w, height: h)
  }

  func moved(from rect: CGRect, by offset: CGSize, in stage: CGSize) -> CGPoint {
    func fraction(_ value: CGFloat, _ range: CGFloat) -> CGFloat {
      range > 0 ? min(1, max(0, value / range)) : 0.5
    }
    return CGPoint(
      x: fraction(rect.minX + offset.width, stage.width - rect.width),
      y: fraction(rect.minY + offset.height, stage.height - rect.height))
  }
}

struct Movable<Content: View>: View {
  let stage: CGSize
  let base: CGRect
  @Binding var placement: Placement
  let editing: Bool
  @ViewBuilder var content: () -> Content
  @GestureState private var drag = CGSize.zero

  var body: some View {
    let rect = placement.rect(stage: stage, base: base)
    let anchor = placement.moved(from: rect, by: drag, in: stage)
    content().frame(width: rect.width, height: rect.height)
      .allowsHitTesting(!editing)
      .overlay {
        if editing {
          RoundedRectangle(cornerRadius: 8).strokeBorder(
            mint, style: StrokeStyle(lineWidth: 2, dash: [6, 4])
          )
          .overlay {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").padding(9).background(
              .black.opacity(0.75), in: Circle())
          }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(coordinateSpace: .named("stage"))
              .updating($drag) { value, state, _ in state = value.translation }
              .onEnded {
                placement.anchor = placement.moved(from: rect, by: $0.translation, in: stage)
              })
        }
      }
      .position(
        x: rect.width / 2 + anchor.x * (stage.width - rect.width),
        y: rect.height / 2 + anchor.y * (stage.height - rect.height))
  }
}

private final class WindowVideo: NSObject, SCStreamDelegate, SCStreamOutput {
  let layer = AVSampleBufferDisplayLayer()
  private var stream: SCStream?
  var failed: (() -> Void)?
  init(filter: SCContentFilter) {
    super.init()
    layer.videoGravity = .resizeAspect
    let config = SCStreamConfiguration()
    let size = filter.contentRect.size
    let factor = min(CGFloat(filter.pointPixelScale), 1920 / max(1, size.width, size.height))
    config.width = max(2, Int(size.width * factor) / 2 * 2)
    config.height = max(2, Int(size.height * factor) / 2 * 2)
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.ignoreShadowsSingleWindow = true
    config.capturesAudio = false
    config.showsCursor = true
    let capture = SCStream(filter: filter, configuration: config, delegate: self)
    stream = capture
    do {
      try capture.addStreamOutput(
        self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "Mira.window"))
      capture.startCapture { [weak self] error in if error != nil { self?.report() } }
    } catch { report() }
  }
  private func report() {
    DispatchQueue.main.async { [weak self] in self?.failed?() }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) { report() }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard type == .screen, sample.isValid, sample.imageBuffer != nil else { return }
    let renderer = layer.sampleBufferRenderer
    if renderer.requiresFlushToResumeDecoding { renderer.flush() }
    if renderer.isReadyForMoreMediaData { renderer.enqueue(sample) }
  }
  func stop() {
    failed = nil
    stream?.stopCapture(completionHandler: nil)
    stream = nil
  }
}

final class SceneItem: ObservableObject, Identifiable {
  let id = UUID()
  let title: String
  let aspect: CGFloat
  var image: NSImage?
  var movie: AVQueuePlayer?
  var playerLayer: AVPlayerLayer?
  private var loop: AVPlayerLooper?
  private var window: WindowVideo?
  var display: CALayer? { window?.layer }
  @Published var placement: Placement
  @Published var playing = true
  @Published var muted = true
  @Published var failed = false
  private var status: NSKeyValueObservation?

  init(title: String, aspect: CGFloat, index: Int) {
    self.title = title
    self.aspect = max(0.05, aspect)
    placement = Placement(
      anchor: CGPoint(x: index % 2 == 0 ? 0.015 : 0.985, y: [0.5, 0.02, 0.98][(index / 2) % 3]),
      scale: 0.29)
  }
  convenience init(filter: SCContentFilter, index: Int) {
    let rect = filter.contentRect
    self.init(title: "Ventana en vivo", aspect: rect.width / max(1, rect.height), index: index)
    window = WindowVideo(filter: filter)
    window?.failed = { [weak self] in self?.failed = true }
  }
  @MainActor convenience init?(file: URL, index: Int) async {
    if let photo = NSImage(contentsOf: file), photo.isValid, photo.size.height > 0 {
      self.init(
        title: file.lastPathComponent, aspect: photo.size.width / photo.size.height, index: index)
      image = photo
    } else {
      let asset = AVURLAsset(url: file)
      guard let track = try? await asset.loadTracks(withMediaType: .video).first,
        let (natural, transform) = try? await track.load(.naturalSize, .preferredTransform)
      else { return nil }
      let size = natural.applying(transform)
      self.init(
        title: file.lastPathComponent, aspect: abs(size.width) / max(1, abs(size.height)),
        index: index)
      let player = AVQueuePlayer()
      player.isMuted = true
      loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
      let markFailed: @MainActor @Sendable () -> Void = { [weak self] in self?.failed = true }
      status = loop?.observe(\.status, options: [.initial, .new]) { item, _ in
        if item.status == .failed { Task { @MainActor in markFailed() } }
      }
      movie = player
      playerLayer = AVPlayerLayer(player: player)
      player.play()
    }
  }
  func stop() {
    status = nil
    movie?.pause()
    loop?.disableLooping()
    movie?.removeAllItems()
    window?.stop()
  }
}

final class SceneBoard: NSObject, ObservableObject, SCContentSharingPickerObserver {
  @Published var items: [SceneItem] = []
  @Published var error = ""
  private var listening = false
  private var imports = [Task<Void, Never>]()
  func addFiles() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image, .movie]
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    error = ""
    let urls = panel.urls
    imports.append(
      Task { @MainActor in
        for url in urls {
          guard !Task.isCancelled else { return }
          if let item = await SceneItem(file: url, index: items.count) {
            guard !Task.isCancelled else {
              item.stop()
              return
            }
            items.append(item)
          } else {
            error = "No se pudo abrir uno de los archivos."
          }
        }
      })
  }
  func pick() {
    error = ""
    let picker = SCContentSharingPicker.shared
    var config = SCContentSharingPickerConfiguration()
    config.allowedPickerModes = [.singleWindow]
    config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? ""]
    config.allowsChangingSelectedContent = false
    picker.defaultConfiguration = config
    if !listening {
      picker.add(self)
      listening = true
    }
    picker.isActive = true
    picker.present(using: .window)
  }
  func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {}
  func contentSharingPickerStartDidFailWithError(_ error: Error) {
    DispatchQueue.main.async { self.error = "No se pudo abrir el selector de ventanas." }
  }
  func contentSharingPicker(
    _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
  ) {
    DispatchQueue.main.async {
      guard self.listening, stream == nil, filter.style == .window else { return }
      self.items.append(SceneItem(filter: filter, index: self.items.count))
    }
  }
  func close() {
    imports.forEach { $0.cancel() }
    imports.removeAll()
    if listening {
      listening = false
      SCContentSharingPicker.shared.remove(self)
      SCContentSharingPicker.shared.isActive = false
    }
    items.forEach { $0.stop() }
    items.removeAll()
  }
}

private struct LayerView: NSViewRepresentable {
  let layer: CALayer
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    view.layer = layer
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}

struct ItemView: View {
  @ObservedObject var item: SceneItem
  let stage: CGSize
  let editing: Bool
  var body: some View {
    let width = min(stage.width, stage.height * item.aspect / item.placement.scale)
    Movable(
      stage: stage, base: CGRect(x: 0, y: 0, width: width, height: width / item.aspect),
      placement: $item.placement, editing: editing
    ) {
      Group {
        if item.failed {
          Color.black.overlay(Text("Sin señal"))
        } else if let image = item.image {
          Image(nsImage: image).resizable().scaledToFit()
        } else if let layer = item.playerLayer {
          LayerView(layer: layer)
        } else if let layer = item.display {
          LayerView(layer: layer)
        }
      }.allowsHitTesting(false).overlay { Color.clear.contentShape(Rectangle()).onTapGesture {} }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
  }
}

struct ItemControls: View {
  @ObservedObject var item: SceneItem
  let remove: () -> Void
  let front: () -> Void
  var body: some View {
    VStack(spacing: 6) {
      HStack {
        Text(item.title).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button(action: front) { Image(systemName: "square.2.layers.3d.top.filled") }.help(
          "Traer al frente")
        Button(action: remove) { Image(systemName: "xmark.circle") }.help("Quitar")
      }
      HStack {
        if let player = item.movie {
          Button {
            item.playing.toggle()
            if item.playing { player.play() } else { player.pause() }
          } label: {
            Image(systemName: item.playing ? "pause.fill" : "play.fill")
          }
          Button {
            item.muted.toggle()
            player.isMuted = item.muted
          } label: {
            Image(systemName: item.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
          }
        }
        Slider(value: $item.placement.scale, in: 0.09...1).tint(mint).accessibilityLabel(
          "Tamaño de \(item.title)")
      }
    }.padding(8).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
  }
}
