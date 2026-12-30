import SwiftUI

struct ReturnPanel: View {
  let showPanel: () -> Void
  @State private var hovering = false
  @State private var hint = true
  @State private var monitor: Any?

  var body: some View {
    Button(action: showPanel) {
      Label("Volver al panel   Esc", systemImage: "sidebar.left")
        .font(.headline).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 9)
        .background(.black.opacity(0.86), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
    }
    .buttonStyle(.plain)
    .keyboardShortcut("b", modifiers: [.command, .shift])
    .opacity(hint || hovering ? 1 : 0)
    .allowsHitTesting(hint || hovering)
    .padding(.top, 6)
    .frame(maxWidth: .infinity, minHeight: 60)
    .background(PointerArea(hovering: $hovering))
    .task {
      try? await Task.sleep(for: .seconds(2))
      hint = false
    }
    .onAppear {
      guard monitor == nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        guard event.window === NSApp.mainWindow, event.keyCode == 53,
          event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        else { return event }
        if !event.isARepeat { showPanel() }
        return nil
      }
    }
    .onDisappear {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}

private struct PointerArea: NSViewRepresentable {
  @Binding var hovering: Bool
  final class Region: NSView {
    var changed: (Bool) -> Void = { _ in }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
      addTrackingArea(
        NSTrackingArea(
          rect: .zero,
          options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
          owner: self))
    }
    override func mouseEntered(with event: NSEvent) { changed(true) }
    override func mouseMoved(with event: NSEvent) { changed(true) }
    override func mouseExited(with event: NSEvent) { changed(false) }
  }
  func makeNSView(context: Context) -> Region {
    let view = Region()
    view.changed = { value in if hovering != value { hovering = value } }
    return view
  }
  func updateNSView(_ view: Region, context: Context) {}
}
