import SwiftUI

struct ReturnPanel: View {
  let showPanel: () -> Void
  @State private var monitor: Any?

  var body: some View {
    Button(action: showPanel) {
      Label("Volver al panel", systemImage: "sidebar.left")
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(mint)
        .padding(.horizontal, 11).frame(height: 26)
        .background(mint.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(mint.opacity(0.38)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .keyboardShortcut("b", modifiers: [.command, .shift])
    .padding(.leading, 14)
    .padding(.top, 4)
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
