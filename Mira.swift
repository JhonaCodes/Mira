import SwiftUI

let mint = Color(red: 0.38, green: 0.93, blue: 0.77)
let panel = Color(red: 0.098, green: 0.11, blue: 0.13)
let muted = Color(white: 0.69)
struct Dashboard: View {
  @ObservedObject var model: Model
  @State private var browsing: Device?
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 10) {
        Image(systemName: "rectangle.on.rectangle").font(.system(size: 21, weight: .bold))
          .foregroundStyle(mint)
        Text("Mira").font(.system(size: 23, weight: .bold, design: .rounded))
      }.padding(.vertical, 6)
      Button {
        model.toggleGrid()
      } label: {
        HStack {
          Image(systemName: "square.grid.2x2.fill")
          Text("Cuadrícula").fontWeight(.medium)
          Spacer()
          Text("⌘G").font(.caption)
        }.padding(11).foregroundStyle(model.grid ? mint : muted)
          .background(
            model.grid ? mint.opacity(0.12) : .white.opacity(0.04),
            in: RoundedRectangle(cornerRadius: 10)
          )
          .contentShape(Rectangle())
      }.keyboardShortcut("g").help("Alternar entre cuadrícula y pantalla individual")
      Button {
        model.enterStudio()
      } label: {
        HStack {
          Image(systemName: "video.fill").foregroundStyle(mint)
          Text("Stream").fontWeight(.medium)
          Spacer()
          Text("⌘B").font(.caption).foregroundStyle(muted)
        }.padding(11).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
          .contentShape(Rectangle())
      }.keyboardShortcut("b")
      HStack {
        Text("DISPOSITIVOS").tracking(1.3).font(.system(size: 10, weight: .bold))
        Text("\(model.list.count)").font(.caption.bold()).padding(.horizontal, 6).background(
          .white.opacity(0.08), in: Capsule())
        Spacer()
        Button {
          model.scan()
        } label: {
          Image(systemName: "arrow.clockwise")
        }.help("Buscar dispositivos")
      }.foregroundStyle(muted)
      ScrollView {
        VStack(spacing: 7) {
          if model.list.isEmpty { Text("Sin dispositivos").foregroundStyle(muted) }
          ForEach(model.list) { d in
            let chosen = model.selected == d
            Button {
              model.focus(d)
            } label: {
              HStack(spacing: 10) {
                Image(systemName: d.model.hasPrefix("TB") ? "ipad" : "iphone").font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                  Text(d.model).font(.headline).lineLimit(1)
                  Text(
                    d.ready
                      ? (d.apple ? d.link : d.id)
                      : d.state == "unauthorized" ? "Sin autorizar" : "Desconectado"
                  ).font(.system(size: 11, design: .monospaced)).foregroundStyle(muted).lineLimit(1)
                    .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Circle().fill(d.ready ? mint : .orange).frame(width: 7, height: 7)
              }.padding(12).foregroundStyle(chosen ? mint : .white)
                .background(
                  chosen ? mint.opacity(0.095) : .clear, in: RoundedRectangle(cornerRadius: 12)
                )
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(mint.opacity(chosen ? 0.28 : 0)))
                .contentShape(Rectangle())
            }.help(d.id)
          }
        }.padding(1)
      }
      if let device = model.selected, device.apple, let feed = model.feeds[device.id] {
        AppleInputButton(input: feed.appleInput)
      }
      if model.list.contains(where: { !$0.apple && $0.ready }) {
        Toggle(isOn: $model.keepAwake) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Mantener encendido").font(.system(size: 12, weight: .medium))
            Text("Android en pantalla").font(.caption).foregroundStyle(muted)
          }
        }.toggleStyle(.switch).controlSize(.small).tint(mint).padding(.horizontal, 5)
          .help("Evita el reposo por inactividad mientras Mira muestra el dispositivo.")
      }
      if let device = model.selected, device.ready, !device.apple {
        Button {
          browsing = device
        } label: {
          HStack {
            Image(systemName: "folder.badge.gearshape").foregroundStyle(mint)
            Text("Archivos de Android")
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
          }.padding(6).contentShape(Rectangle())
        }.keyboardShortcut("e")
      }
      Divider()
      Button {
        model.openFolder()
      } label: {
        HStack {
          Image(systemName: "folder").foregroundStyle(mint)
          Text("Mis capturas")
          Spacer()
          Image(systemName: "arrow.up.right").foregroundStyle(muted).font(.caption)
        }
        .padding(6).contentShape(Rectangle())
      }.keyboardShortcut("o").help("Abrir Imágenes/Mira en Finder")
    }.padding(17).frame(width: 238).background(panel).sheet(item: $browsing) { device in
      FilesView(device: device).buttonStyle(.automatic)
    }
  }
  var header: some View {
    HStack(spacing: 14) {
      Text(model.selected?.model ?? "Pantalla").font(.system(size: 19, weight: .semibold))
        .lineLimit(1)
      if !model.mode.isEmpty {
        HStack(spacing: 6) {
          Circle().frame(width: 6, height: 6)
          Text(model.mode).font(.caption.weight(.semibold))
        }.foregroundStyle(model.mode == "En vivo" ? mint : .orange).fixedSize()
      }
      Spacer()
      HStack(spacing: 8) {
        Button {
          model.rotate()
        } label: {
          Label("Girar", systemImage: "rotate.right").font(.headline).fixedSize().padding(6)
        }.keyboardShortcut("t").help("Girar 90° en el dispositivo (⌘T)")
        if model.selected?.apple != true {
          Button {
            model.rotate(automatic: true)
          } label: {
            Image(systemName: "lock.open.rotation").font(.title3).padding(6)
          }.keyboardShortcut("t", modifiers: [.command, .shift])
            .accessibilityLabel("Rotación automática").help(
              "Activar rotación automática en Android (⌘⇧T)")
        }
      }.disabled(model.selected?.ready != true || model.rotating)
      Button {
        model.reconnect()
      } label: {
        Image(systemName: "arrow.triangle.2.circlepath").font(.title3).padding(6)
      }.keyboardShortcut("r").help("Reconectar video").disabled(model.selected?.ready != true)
      Button {
        model.capture()
      } label: {
        Label(model.busy ? "Guardando…" : "Capturar", systemImage: "camera.fill").font(.headline)
          .foregroundStyle(.black).padding(.horizontal, 16).padding(.vertical, 10).background(
            mint, in: Capsule())
      }.keyboardShortcut("s").disabled(model.selected?.ready != true || model.busy).help(
        "Guardar captura PNG (⌘S)")
    }.padding(.horizontal, 22).frame(height: 70)
  }
  var viewer: some View {
    ZStack {
      Canvas { context, size in
        var dots = Path()
        for x in stride(from: 10.0, to: size.width, by: 20) {
          for y in stride(from: 10.0, to: size.height, by: 20) {
            dots.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
          }
        }
        context.fill(dots, with: .color(.white.opacity(0.09)))
      }
      if let frame = model.frame {
        Image(decorative: frame, scale: 1).resizable().scaledToFit()
          .overlay {
            if let id = model.selected?.id, let feed = model.feeds[id] {
              TouchSurface(feed: feed, frame: frame, model: model)
            }
          }
          .padding(5).background(.black, in: RoundedRectangle(cornerRadius: 9))
          .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.22)))
          .shadow(color: .black.opacity(0.45), radius: 14, y: 6).padding(22)
      } else if model.selected?.ready == true && model.mode.isEmpty {
        VStack(spacing: 14) {
          ProgressView()
          Text("Conectando…")
        }
      } else {
        VStack(spacing: 14) {
          Image(systemName: "cable.connector").font(.system(size: 40)).foregroundStyle(mint)
          Text(
            model.mode == "Sin señal"
              ? "Sin señal"
              : model.selected == nil ? "Conectá un Android o iPhone" : "Revisá la conexión"
          ).font(.title2.bold())
          Text(
            !model.issue.isEmpty
              ? model.issue
              : model.mode == "Sin señal"
                ? (model.selected?.apple == true
                  ? "Desbloqueá el iPhone, aceptá Confiar y comprobá el modo desarrollador y la compatibilidad de Xcode."
                  : "Desbloqueá la pantalla o reconectá el cable.")
                : model.selected?.hint
                  ?? "En Android, activá la depuración USB. En iPhone, desbloqueá y aceptá Confiar en esta Mac."
          ).foregroundStyle(muted).multilineTextAlignment(.center).frame(maxWidth: 310)
        }
      }
    }.background(Color(white: 0.056))
  }
  var body: some View {
    Group {
      if model.streamIDs != nil {
        Studio(model: model)
      } else {
        dashboard
      }
    }.frame(minWidth: 780, minHeight: 510).buttonStyle(.plain).background(Color(white: 0.085))
      .preferredColorScheme(.dark)
  }
  var dashboard: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      VStack(spacing: 0) {
        header
        Divider()
        if model.grid && !model.list.isEmpty {
          Wall(model: model)
        } else {
          viewer
          if let id = model.selected?.id, let feed = model.feeds[id] {
            DeviceBar(feed: feed, model: model).padding(.bottom, 6)
          }
        }
        Divider()
        HStack(spacing: 9) {
          if !model.message.isEmpty {
            Text(model.message).lineLimit(1)
            if let url = model.last {
              Button("Ver en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .foregroundStyle(mint)
            }
          } else if model.grid && !model.list.isEmpty {
            Text("Clic para tocar · Doble clic en el título para ampliar").lineLimit(1)
            Spacer()
            Text("\(model.list.count) en cuadrícula").foregroundStyle(mint)
          } else if let d = model.selected, d.ready {
            Image(systemName: d.link.contains("USB") ? "cable.connector" : "network")
            Text(d.link)
            if let frame = model.frame { Text("·  Vista de \(frame.width) × \(frame.height) px") }
            Spacer()
            Text(d.apple ? "PNG de pantalla   ⌘S" : "PNG original   ⌘S")
          } else {
            Text("Detección automática")
          }
        }.font(.system(size: 12)).foregroundStyle(muted).padding(.horizontal, 22).frame(
          maxWidth: .infinity, alignment: .leading
        ).frame(height: 40)
      }
    }
  }
}

final class Delegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.activate(ignoringOtherApps: true)
    Model.shared.start()
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ notification: Notification) { Model.shared.finish() }
}
@main struct MiraApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  var body: some Scene {
    Window("Mira", id: "main") { Dashboard(model: .shared) }
      .defaultSize(width: 1100, height: 720).windowStyle(.hiddenTitleBar)
  }
}
