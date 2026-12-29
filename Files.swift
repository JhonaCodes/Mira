import SwiftUI

struct Entry: Identifiable {
  let id: String
  let directory: Bool
  let size: Int64
  var icon: String {
    if directory { return "folder.fill" }
    switch (id as NSString).pathExtension.lowercased() {
    case "mp4", "mkv", "webm", "mov", "avi", "3gp": return "film"
    case "jpg", "jpeg", "png", "heic", "webp", "gif": return "photo"
    case "mp3", "aac", "wav", "m4a": return "music.note"
    default: return "doc"
    }
  }
  static func list(_ serial: String, _ path: String) -> [Entry]? {
    let escaped = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    let cmd =
      "cd \(escaped) && ls -a . >/dev/null && find . -mindepth 1 -maxdepth 1 -printf '%M %s\\n%p\\0' && printf 'OK'"
    guard let data = run(["-s", serial, "exec-out", cmd]), data.suffix(2) == Data("OK".utf8) else {
      return nil
    }
    return data.dropLast(2).split(separator: 0).compactMap { part -> Entry? in
      guard let item = String(bytes: part, encoding: .utf8), let split = item.firstIndex(of: "\n")
      else { return nil }
      let fields = item[..<split].split(separator: " ")
      let raw = item[item.index(after: split)...]
      guard fields.count == 2, let mode = fields[0].first, let size = Int64(fields[1]),
        raw.hasPrefix("./")
      else { return nil }
      let name = String(raw.dropFirst(2))
      guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
        mode == "d" || mode == "-"
      else { return nil }
      return Entry(id: name, directory: mode == "d", size: size)
    }.sorted { a, b in
      a.directory != b.directory
        ? a.directory : a.id.localizedStandardCompare(b.id) == .orderedAscending
    }
  }
}

final class Transfer {
  private let lock = NSLock()
  private var task: Process?
  private var cancelled = false
  var stopped: Bool { lock.withLock { cancelled } }
  func cancel() {
    lock.withLock {
      cancelled = true
      if let task, task.isRunning { task.terminate() }
    }
  }
  func copy(_ entry: Entry, from path: String, serial: String, to destination: URL) throws -> URL {
    let fm = FileManager.default
    let staging = destination.appendingPathComponent(".mira-" + UUID().uuidString)
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: staging) }
    let temp = staging.appendingPathComponent("item")
    let p = process(["-s", serial, "pull", path + "/" + entry.id, temp.path])
    try lock.withLock {
      guard !cancelled else { throw CancellationError() }
      task = p
      try p.run()
    }
    p.waitUntilExit()
    guard !stopped, p.terminationStatus == 0 else { throw Failure.stream }
    let attrs = try fm.attributesOfItem(atPath: temp.path)
    let kind = attrs[.type] as? FileAttributeType
    guard
      entry.directory
        ? kind == .typeDirectory
        : kind == .typeRegular && (attrs[.size] as? NSNumber)?.int64Value == entry.size
    else { throw Failure.stream }
    let original = destination.appendingPathComponent(entry.id)
    var target = original
    var i = 2
    while fm.fileExists(atPath: target.path) {
      let ext = entry.directory ? "" : original.pathExtension
      let base = ext.isEmpty ? entry.id : original.deletingPathExtension().lastPathComponent
      target = destination.appendingPathComponent(base + " (\(i))" + (ext.isEmpty ? "" : "." + ext))
      i += 1
    }
    try fm.moveItem(at: temp, to: target)
    return target
  }
}

struct FilesView: View {
  let device: Device
  @Environment(\.dismiss) var dismiss
  @State private var parts = [String]()
  @State private var entries = [Entry]()
  @State private var selected = Set<String>()
  @State private var filter = ""
  @State private var loading = false
  @State private var status = ""
  @State private var active: Transfer?
  @State private var saved = [URL]()
  var path: String { (["/sdcard"] + parts).joined(separator: "/") }
  var visible: [Entry] {
    entries.filter { filter.isEmpty || $0.id.localizedCaseInsensitiveContains(filter) }
  }
  func load(_ new: [String]) {
    guard active == nil, !loading else { return }
    parts = new
    let remote = path
    selected.removeAll()
    entries = []
    filter = ""
    saved = []
    status = "Leyendo…"
    loading = true
    DispatchQueue.global().async {
      let result = Entry.list(device.id, remote)
      DispatchQueue.main.async {
        entries = result ?? []
        status =
          result == nil
          ? "Sin acceso. Revisá los permisos o la conexión." : "\(entries.count) elementos"
        loading = false
      }
    }
  }
  func copy() {
    let items = visible.filter { selected.contains($0.id) }
    guard active == nil, !items.isEmpty else { return }
    let dialog = NSOpenPanel()
    dialog.canChooseDirectories = true
    dialog.canChooseFiles = false
    dialog.canCreateDirectories = true
    dialog.prompt = "Copiar aquí"
    guard dialog.runModal() == .OK, let destination = dialog.url else { return }
    let transfer = Transfer()
    let remote = path
    active = transfer
    saved = []
    DispatchQueue.global(qos: .userInitiated).async {
      var urls = [URL]()
      for (i, item) in items.enumerated() {
        if transfer.stopped { break }
        DispatchQueue.main.async { status = "\(i+1) de \(items.count) · \(item.id)" }
        if let url = try? transfer.copy(item, from: remote, serial: device.id, to: destination) {
          urls.append(url)
        }
      }
      let completed = urls
      DispatchQueue.main.async {
        active = nil
        saved = completed
        status =
          (transfer.stopped ? "Cancelado · " : "") + "\(completed.count) de \(items.count) copiados"
          + (completed.count < items.count && !transfer.stopped
            ? " · Revisá permisos y espacio" : "")
      }
    }
  }
  var body: some View {
    VStack(spacing: 14) {
      HStack {
        Text("Archivos · " + device.model).font(.title2.bold())
        Spacer()
        Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction).disabled(active != nil)
      }
      HStack {
        Button {
          load([])
        } label: {
          Image(systemName: "house")
        }.help("Almacenamiento compartido")
        Button {
          load(Array(parts.dropLast()))
        } label: {
          Image(systemName: "chevron.left")
        }.disabled(parts.isEmpty)
        Text(path).lineLimit(1).truncationMode(.head).foregroundStyle(mint)
        Spacer()
        Button {
          load(parts)
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        TextField("Buscar aquí", text: $filter).frame(width: 155).onChange(of: filter) { _, _ in
          selected = []
        }
      }.disabled(active != nil || loading)
      List(visible, selection: $selected) { item in
        HStack {
          Image(systemName: item.icon).foregroundStyle(item.directory ? mint : muted).frame(
            width: 24)
          Text(item.id).lineLimit(1).truncationMode(.middle)
          Spacer()
          if item.directory {
            Button("Abrir") { load(parts + [item.id]) }.buttonStyle(.borderless).foregroundStyle(
              mint)
          } else {
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
              .foregroundStyle(muted)
          }
        }.padding(.vertical, 3).contentShape(Rectangle()).simultaneousGesture(
          TapGesture(count: 2).onEnded { if item.directory { load(parts + [item.id]) } }
        ).tag(item.id)
      }.disabled(active != nil).overlay { if loading { ProgressView() } }
      HStack {
        if active != nil { ProgressView().controlSize(.small) }
        Text(status).lineLimit(1).truncationMode(.middle)
        Spacer()
        if let active {
          Button("Cancelar") { active.cancel() }
        } else {
          if !saved.isEmpty {
            Button("Ver en Finder") { NSWorkspace.shared.activateFileViewerSelecting(saved) }
          }
          Button("Copiar a la Mac (\(selected.count))") { copy() }.buttonStyle(.borderedProminent)
            .disabled(selected.isEmpty)
        }
      }
    }.padding(22).frame(width: 700, height: 470).background(panel).preferredColorScheme(.dark)
      .interactiveDismissDisabled(active != nil).onAppear { load([]) }.onDisappear {
        active?.cancel()
      }
  }
}
