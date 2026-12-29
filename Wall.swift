import SwiftUI

struct EqualGrid {
  let columns: Int
  let rows: Int
  let width: CGFloat
  let height: CGFloat
  let gap: CGFloat

  init(count: Int, size: CGSize) {
    let n = max(1, count)
    let spacing: CGFloat = n > 9 ? 5 : 10
    gap = spacing
    // Prefer a full rectangle. Keep incomplete rows centered without stretching tiles.
    var best = CGFloat.infinity
    var choice = 1
    for c in 1...n {
      let r = (n + c - 1) / c
      let w = max(1, (size.width - spacing * CGFloat(c - 1)) / CGFloat(c))
      let h = max(1, (size.height - spacing * CGFloat(r - 1)) / CGFloat(r))
      let empty = CGFloat(c * r - n) / CGFloat(n)
      let shape = abs(log(w / max(1, h - 70) / 0.72))
      let score = shape + empty * 1.75
      if score < best {
        best = score
        choice = c
      }
    }
    columns = choice
    rows = (n + choice - 1) / choice
    width = max(1, (size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    height = max(1, (size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
  }

  func center(_ i: Int, count: Int) -> CGPoint {
    let row = i / columns
    let used = min(columns, count - row * columns)
    return CGPoint(
      x: width / 2 + (CGFloat(i % columns) + CGFloat(columns - used) / 2) * (width + gap),
      y: height / 2 + CGFloat(row) * (height + gap))
  }
}

struct Wall: View {
  @ObservedObject var model: Model
  var body: some View {
    GeometryReader { geometry in
      let devices = model.list
      let grid = EqualGrid(count: devices.count, size: geometry.size)
      ZStack(alignment: .topLeading) {
        ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
          Group {
            if let feed = model.feeds[device.id] {
              LiveTile(
                feed: feed, model: model, selected: model.selected == device,
                compact: grid.height < 155 || grid.width < 145)
            } else {
              VStack(spacing: 6) {
                Image(systemName: "lock.fill").foregroundStyle(.orange)
                Text(device.model).bold()
                Text(device.hint).font(.caption).foregroundStyle(muted)
              }.multilineTextAlignment(.center).padding(8).frame(
                maxWidth: .infinity, maxHeight: .infinity)
            }
          }
          .frame(width: grid.width, height: grid.height)
          .background(panel, in: RoundedRectangle(cornerRadius: 12))
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .overlay(
            RoundedRectangle(cornerRadius: 12).strokeBorder(
              model.selected == device ? mint : .white.opacity(0.10),
              lineWidth: model.selected == device ? 2 : 1)
          )
          .contentShape(Rectangle())

          .accessibilityElement(children: .contain)
          .accessibilityAction(named: "Ampliar") { model.focus(device) }
          .position(grid.center(index, count: devices.count))
        }
      }.frame(width: geometry.size.width, height: geometry.size.height)
    }.padding(12).background(Color(white: 0.056))
  }
}

struct LiveTile: View {
  @ObservedObject var feed: Feed
  let model: Model
  let selected: Bool
  let compact: Bool
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        Circle().fill(feed.mode == "En vivo" ? mint : .orange).frame(width: 6, height: 6)
        Text(feed.device.model).font(.system(size: compact ? 10 : 12, weight: .semibold)).lineLimit(
          1
        )
        .foregroundStyle(selected ? mint : .white)
        Spacer(minLength: 0)
        if !compact {
          ViewThatFits(in: .horizontal) {
            Text(feed.mode.isEmpty ? "Conectando" : feed.mode).font(.caption).fixedSize()
            EmptyView()
          }.foregroundStyle(muted)
        }
        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2).foregroundStyle(
          muted)
      }.padding(.horizontal, compact ? 6 : 12).frame(height: compact ? 22 : 35)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.focus(feed.device) }
        .onTapGesture { model.select(feed.device) }
        .help("Clic para seleccionar · Doble clic para ampliar")
      ZStack {
        Color.black.opacity(0.74).onTapGesture { model.select(feed.device) }
        if let frame = feed.frame {
          Image(decorative: frame, scale: 1).resizable().scaledToFit()
            .overlay { TouchSurface(feed: feed, frame: frame, model: model) }
            .accessibilityLabel("Pantalla de \(frame.width) × \(frame.height)")
        } else if feed.mode.isEmpty {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
      DeviceBar(feed: feed, model: model)
    }
  }
}
