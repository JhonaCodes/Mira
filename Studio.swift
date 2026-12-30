import AVFoundation
import SwiftUI

private final class FaceCamera: ObservableObject {
  @Published private(set) var enabled = false
  @Published private(set) var session: AVCaptureSession?
  @Published private(set) var message = ""
  private let queue = DispatchQueue(label: "Mira.camera")
  private var generation = 0

  func setEnabled(_ value: Bool) {
    generation += 1
    let ticket = generation
    enabled = value
    message = ""
    if let old = session {
      session = nil
      queue.async { old.stopRunning() }
    }
    guard value else { return }
    message = "Iniciando cámara…"
    AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
      DispatchQueue.main.async {
        guard let self, self.generation == ticket else { return }
        guard granted else {
          self.enabled = false
          self.message =
            "Permití el acceso en Ajustes del Sistema → Privacidad y seguridad → Cámara."
          return
        }
        self.start(ticket)
      }
    }
  }

  private func start(_ ticket: Int) {
    queue.async {
      let capture = AVCaptureSession()
      let cameras = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified
      ).devices.filter { $0.modelID != "iOS Device" && !$0.hasMediaType(.muxed) }
      if let camera = cameras.first(where: { $0.deviceType == .builtInWideAngleCamera })
        ?? cameras.first,
        let input = try? AVCaptureDeviceInput(device: camera), capture.canAddInput(input)
      {
        capture.addInput(input)
        if capture.canSetSessionPreset(.hd1280x720) { capture.sessionPreset = .hd1280x720 }
        capture.startRunning()
      }
      let running = capture.isRunning
      DispatchQueue.main.async {
        guard self.generation == ticket else {
          self.queue.async { capture.stopRunning() }
          return
        }
        if running {
          self.session = capture
          self.message = ""
        } else {
          self.enabled = false
          self.message = "Cámara no disponible. Revisá la conexión y volvé a activarla."
        }
      }
    }
  }
}

private struct CameraPreview: NSViewRepresentable {
  let session: AVCaptureSession
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    let preview = AVCaptureVideoPreviewLayer(session: session)
    preview.videoGravity = .resizeAspectFill
    if let connection = preview.connection, connection.isVideoMirroringSupported {
      connection.automaticallyAdjustsVideoMirroring = false
      connection.isVideoMirrored = true
    }
    view.layer = preview
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}

private struct StudioPhone: View {
  @ObservedObject var feed: Feed
  let model: Model
  var body: some View {
    if let frame = feed.frame {
      Image(decorative: frame, scale: 1).resizable().scaledToFit()
        .overlay { TouchSurface(feed: feed, frame: frame, model: model) }
        .accessibilityLabel(feed.device.model)
        .shadow(color: .black.opacity(0.34), radius: 8, y: 4)
    } else if feed.mode.isEmpty {
      ProgressView()
    } else {
      Label("Sin señal", systemImage: "wifi.slash").foregroundStyle(muted)
    }
  }
}

struct Studio: View {
  @ObservedObject var model: Model
  @StateObject private var camera = FaceCamera()
  @State private var clean = false
  @State private var scale = 0.27
  @State private var anchor = CGPoint(x: 1, y: 1)
  @GestureState private var translation = CGSize.zero

  var body: some View {
    HStack(spacing: 0) {
      if !clean { settings }
      GeometryReader { geo in
        let devices = model.sources
        let grid = EqualGrid(count: devices.count, size: geo.size)
        ZStack {
          LinearGradient(
            colors: [Color(red: 0.065, green: 0.135, blue: 0.16), Color(white: 0.045)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
          if devices.isEmpty && !clean {
            Label("Elegí los celulares que querés mostrar", systemImage: "iphone")
              .foregroundStyle(muted)
          }
          ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
            if let feed = model.feeds[device.id] {
              StudioPhone(feed: feed, model: model)
                .frame(width: grid.width, height: grid.height)
                .position(grid.center(index, count: devices.count))
            }
          }
          if let session = camera.session { inset(session, in: geo.size) }
        }.coordinateSpace(name: "stage")
      }.padding(14).background(Color(white: 0.045))
        .background {
          if clean {
            Button("Mostrar panel") { clean = false }
              .keyboardShortcut("b", modifiers: [.command, .shift]).opacity(0)
          }
        }
    }.onExitCommand { clean = false }
      .onDisappear { camera.setEnabled(false) }
  }

  private var settings: some View {
    VStack(alignment: .leading, spacing: 16) {
      Button {
        model.leaveStudio()
      } label: {
        Label("Volver a Mira", systemImage: "chevron.left").foregroundStyle(muted)
      }.keyboardShortcut("b")
      Label("Stream", systemImage: "video.fill").font(.title.bold()).foregroundStyle(mint)
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text("PANTALLAS · \(model.sources.count)").tracking(1).font(.caption.bold())
            .foregroundStyle(muted)
          if model.list.isEmpty { Text("Conectá un celular").foregroundStyle(muted) }
          ForEach(model.list) { device in
            let active = model.streamIDs?.contains(device.id) == true
            Button {
              model.toggleSource(device)
            } label: {
              HStack {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(active ? mint : muted)
                Text(device.model).lineLimit(1)
                Spacer()
              }.padding(10).background(
                active ? mint.opacity(0.10) : Color.white.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 9)
              ).contentShape(Rectangle())
            }.disabled(!device.ready).help(device.id)
            if device.apple, let feed = model.feeds[device.id] {
              AppleInputButton(input: feed.appleInput)
            }
          }
          Divider()
          Toggle("Mi cámara", isOn: Binding(get: { camera.enabled }, set: camera.setEnabled))
            .toggleStyle(.switch).tint(mint)
          if !camera.message.isEmpty {
            Text(camera.message).font(.callout).foregroundStyle(.orange).fixedSize(
              horizontal: false, vertical: true)
          }
          if camera.session != nil {
            HStack {
              Image(systemName: "minus")
              Slider(value: $scale, in: 0.16...0.55).tint(mint).accessibilityLabel(
                "Tamaño de cámara")
              Image(systemName: "plus")
            }
            Text("Arrastrá el recuadro para moverlo.").font(.callout).foregroundStyle(muted)
          }
        }.padding(2)
      }
      Text("Grabá con ⇧⌘5 en tu Mac. Para volver al panel, usá Esc o ⇧⌘B.")
        .font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      Button {
        clean = true
      } label: {
        Label("Vista limpia", systemImage: "rectangle.expand.vertical").font(.headline)
          .frame(maxWidth: .infinity).padding(11).foregroundStyle(.black).background(
            mint, in: Capsule())
      }.keyboardShortcut("b", modifiers: [.command, .shift])
    }.padding(18).frame(width: 232).background(panel)
  }

  private func inset(_ session: AVCaptureSession, in size: CGSize) -> some View {
    let w = min(size.width * scale, size.height * 0.8)
    let h = w * 0.75
    let dx = max(1, size.width - w - 24)
    let dy = max(1, size.height - h - 24)
    func moved(_ offset: CGSize) -> CGPoint {
      CGPoint(
        x: min(1, max(0, anchor.x + offset.width / dx)),
        y: min(1, max(0, anchor.y + offset.height / dy)))
    }
    let point = moved(translation)
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return CameraPreview(session: session)
      .frame(width: w, height: h).allowsHitTesting(false)
      .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.7), lineWidth: 2))
      .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(coordinateSpace: .named("stage"))
          .updating($translation) { value, state, _ in state = value.translation }
          .onEnded { anchor = moved($0.translation) }
      )
      .position(x: 12 + w / 2 + dx * point.x, y: 12 + h / 2 + dy * point.y)
  }
}
