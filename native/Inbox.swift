import Cocoa

class ThreadButton: NSButton {
  var click: (() -> Void)?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self,
        userInfo: nil))
  }
  override func mouseEntered(with event: NSEvent) {
    layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.11).cgColor
  }
  override func mouseExited(with event: NSEvent) { layer?.backgroundColor = NSColor.clear.cgColor }
  @objc func invoke() { click?() }
  init(_ frame: NSRect, action: @escaping () -> Void) {
    super.init(frame: frame)
    click = action
    title = ""
    isBordered = false
    wantsLayer = true
    layer?.cornerRadius = 10
    target = self
    self.action = #selector(invoke)
  }
  required init?(coder: NSCoder) { fatalError() }
}
class ThreadList: NSView { override var isFlipped: Bool { true } }
@discardableResult func line(
  _ parent: NSView, _ value: String, _ rect: NSRect, _ font: NSFont, _ color: NSColor
) -> NSTextField {
  let label = NSTextField(labelWithString: value)
  label.frame = rect
  label.font = font
  label.textColor = color
  label.lineBreakMode = .byTruncatingTail
  label.maximumNumberOfLines = 1
  parent.addSubview(label)
  return label
}
extension Companion {
  var destinations: [Destination] {
    hosts.flatMap { h -> [Destination] in
      guard let records = cache[h], !offline.contains(h) else { return [] }
      return records.values.filter { $0.included }.map {
        Destination(host: h, task: $0)
      }
    }.sorted { a, b in
      if a.rank != b.rank { return a.rank < b.rank }
      if a.task.updatedAt != b.task.updatedAt {
        return (a.task.updatedAt ?? 0) > (b.task.updatedAt ?? 0)
      }
      return (a.task.orcaSessionId ?? "") < (b.task.orcaSessionId ?? "")
    }
  }
  func hideList() {
    inbox.orderOut(nil)
    listSignature = ""
  }
  @objc func summary() {
    if inbox.isVisible {
      hideList()
      return
    }
    pop.orderOut(nil)
    drawList()
    inbox.orderFrontRegardless()
    sidebar.prepare()
    poll()
  }
  func positionList() {
    let a = (win.screen ?? NSScreen.main!).visibleFrame
    let w = win.frame
    let s = inbox.frame.size
    var x = w.midX - s.width / 2
    var y = w.maxY + 6
    if y + s.height > a.maxY {
      if w.minY - s.height - 6 >= a.minY {
        y = w.minY - s.height - 6
      } else {
        x = w.midX > a.midX ? w.minX - s.width - 6 : w.maxX + 6
        y = w.midY - s.height / 2
      }
    }
    inbox.setFrameOrigin(clamp(NSPoint(x: x.rounded(), y: y.rounded()), s, a))
  }
  func drawList() {
    let items = destinations
    let preview = prefs.bool(forKey: "preview")
    let issues = offline.union(partial).sorted()
    let sig =
      items.map {
        $0.host + ($0.task.orcaSessionId ?? "") + $0.state + $0.task.label
          + String($0.task.updatedAt ?? 0)
      }.joined() + issues.joined() + String(preview)
    guard listSignature != sig else { return }
    listSignature = sig
    let width: CGFloat = 344
    let step: CGFloat = preview ? 78 : 58
    let sections = Set(items.map { $0.rank < 2 }).count
    let contentHeight = max(58, CGFloat(items.count) * step + CGFloat(sections) * 25)
    let viewport = min(contentHeight, step * (preview ? 5 : 6) + 50)
    let height = viewport + 82
    let offset = inbox.isVisible ? scroll.contentView.bounds.origin.y : 0
    inbox.setContentSize(NSSize(width: width, height: height))
    let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    bg.wantsLayer = true
    bg.layer?.cornerRadius = 19
    bg.layer?.masksToBounds = true
    bg.material = .popover
    bg.state = .active
    inbox.contentView = bg
    inbox.hasShadow = true
    line(
      bg, "任务消息", NSRect(x: 17, y: height - 37, width: 90, height: 23),
      .systemFont(ofSize: 16, weight: .bold), .labelColor)
    line(
      bg, "待处理 \(waiting)  ·  进行中 \(working)",
      NSRect(x: 112, y: height - 36, width: 181, height: 20),
      .systemFont(ofSize: 12, weight: .medium), .secondaryLabelColor)
    let close = ThreadButton(NSRect(x: width - 44, y: height - 42, width: 32, height: 32)) {
      [weak self] in self?.hideList()
    }
    close.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "关闭")
    close.contentTintColor = .secondaryLabelColor
    bg.addSubview(close)
    scroll.frame = NSRect(x: 7, y: 32, width: width - 14, height: viewport)
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    let doc = ThreadList(
      frame: NSRect(
        x: 0, y: 0, width: width - 14, height: contentHeight))
    scroll.documentView = doc
    bg.addSubview(scroll)
    let formatter = DateFormatter()
    formatter.dateFormat = "MM/dd HH:mm"
    var yOffset: CGFloat = 0
    for (i, item) in items.enumerated() {
      let pending = item.rank < 2
      let first = i == 0 || pending != (items[i - 1].rank < 2)
      if first {
        line(
          doc, pending ? "待处理" : "进行中", NSRect(x: 12, y: yOffset + 3, width: 180, height: 19),
          .systemFont(ofSize: 12, weight: .semibold), pending ? .systemOrange : .systemTeal)
        yOffset += 25
      }
      let t = item.task
      let button = ThreadButton(
        NSRect(x: 0, y: yOffset, width: width - 14, height: step - 2)
      ) { [weak self] in self?.jump(item) }
      button.setAccessibilityLabel(t.label + " · " + item.source)
      button.toolTip = t.title
      doc.addSubview(button)
      let y: CGFloat = 8
      yOffset += step
      if !first {
        let divider = NSBox(frame: NSRect(x: 24, y: 0, width: width - 48, height: 1))
        divider.boxType = .separator
        button.addSubview(divider)
      }
      line(
        button, "●", NSRect(x: 10, y: y, width: 13, height: 17), .systemFont(ofSize: 10), item.color
      )
      line(
        button, t.label, NSRect(x: 25, y: y, width: 228, height: 19),
        .systemFont(ofSize: 13, weight: .semibold), .labelColor)
      line(
        button, item.state, NSRect(x: 258, y: y, width: 60, height: 17),
        .systemFont(ofSize: 11, weight: .medium), item.color
      ).alignment = .right
      line(
        button, item.source, NSRect(x: 25, y: y + 21, width: 192, height: 16),
        .systemFont(ofSize: 11), .secondaryLabelColor)
      let time = formatter.string(from: Date(timeIntervalSince1970: (t.updatedAt ?? 0) / 1000))
      line(
        button, time, NSRect(x: 217, y: y + 21, width: 101, height: 16),
        .monospacedDigitSystemFont(ofSize: 10, weight: .regular), .secondaryLabelColor
      ).alignment = .right
      if preview {
        line(
          button,
          clean(String((t.lastAssistantMessage ?? "").prefix(180))).replacingOccurrences(
            of: "**", with: ""
          ).replacingOccurrences(of: "`", with: ""),
          NSRect(x: 25, y: y + 40, width: 290, height: 17), .systemFont(ofSize: 12),
          .secondaryLabelColor
        )
      }
    }
    if items.isEmpty {
      line(
        doc, "暂无任务", NSRect(x: 18, y: 18, width: 260, height: 25), .systemFont(ofSize: 13),
        .secondaryLabelColor)
    }
    scroll.contentView.scroll(
      to: NSPoint(x: 0, y: max(0, min(offset, doc.frame.height - viewport))))
    scroll.reflectScrolledClipView(scroll.contentView)
    let footer =
      issues.isEmpty
      ? "共 \(items.count) 个会话  ·  点击任务跳转" : "状态不完整 · " + issues.joined(separator: ", ")
    line(
      bg, footer, NSRect(x: 18, y: 8, width: width - 35, height: 18), .systemFont(ofSize: 11),
      .secondaryLabelColor)
    positionList()
  }
  func jump(_ dest: Destination) {
    guard !navigating else { return }
    navigating = true
    hideList()
    pop.orderOut(nil)
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca").first?
      .activate(options: [])
    let h = dest.host
    let age = Date().timeIntervalSince(refreshedAt[h] ?? .distantPast)
    let recent =
      dest.task.kind == "chat" && !offline.contains(h) && !partial.contains(h) && age >= 0
      && age < 7
    let records: [TaskInfo]? = recent ? cache[h].map { Array($0.values) } : nil
    sidebar.queue.async {
      var error = navigate(dest, cached: records)
      if error == nil, dest.task.kind == "chat", dest.task.state == "done" {
        var arrived = false
        for _ in 0..<35 {
          if dest.task.visible(in: activeTab()) {
            arrived = true
            break
          }
          Thread.sleep(forTimeInterval: 0.1)
        }
        if !arrived { error = "未确认切换到目标对话，保留未读" }
      }
      let resultError = error
      DispatchQueue.main.async {
        self.navigating = false
        if let resultError {
          self.say("未能定位会话", resultError)
        } else if dest.task.state == "done" {
          if let id = dest.task.orcaSessionId, self.cache[h]?[id]?.updatedAt == dest.task.updatedAt
          {
            self.cache[h]?[id]?.unread = false
          }
          self.poll()
          self.syncIndicators()
        }
      }
    }
  }
}
