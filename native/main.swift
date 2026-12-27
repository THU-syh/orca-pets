import Cocoa

let prefs = UserDefaults.standard
let home = FileManager.default.homeDirectoryForCurrentUser
let base = home.appendingPathComponent("Library/Application Support/Orca Pets")
let orca =
  NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.stablyai.orca")
  ?? URL(fileURLWithPath: "/Applications/Orca.app")
struct TaskInfo: Decodable {
  let workspace: String?, repo: String?, kind: String?, paneKey: String?
  let orcaSessionId: String?, state: String?, title: String?, agent: String?,
    lastAssistantMessage: String?, updatedAt: Double?
  var unread = false
  var included: Bool { needs || state == "working" || (state == "done" && unread) }
  var needs: Bool { state == "blocked" || state == "waiting" }
  var label: String { String((title ?? agent ?? "Orca").prefix(60)) }
}
struct Reply: Decodable {
  struct Scope: Decodable {
    struct Target: Decodable { let selector: String? }
    let omittedHostSelectors: [Target]?
  }
  struct Result: Decodable {
    let hostScope: Scope?
    let agents: [TaskInfo]
    let truncated: Bool?
  }
  let result: Result
}
func cli(_ args: [String]) -> Data? {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = orca.appendingPathComponent("Contents/Resources/bin/orca")
  p.arguments = args
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return nil }
  DispatchQueue.global().asyncAfter(deadline: .now() + 12) { if p.isRunning { p.terminate() } }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  guard p.terminationStatus == 0 else { return nil }
  return data
}

func makePanel(_ size: NSSize) -> NSPanel {
  let p = NSPanel(
    contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered, defer: false)
  p.backgroundColor = .clear
  p.isOpaque = false
  p.hasShadow = false
  p.level = .floating
  p.hidesOnDeactivate = false
  p.isReleasedWhenClosed = false
  p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
  return p
}
func clamp(_ pos: NSPoint, _ size: NSSize, _ area: NSRect) -> NSPoint {
  NSPoint(
    x: max(area.minX, min(pos.x, area.maxX - size.width)),
    y: max(area.minY, min(pos.y, area.maxY - size.height)))
}
let scales = [50, 75, 100, 125, 150, 175, 200]
var currentScale: Int {
  let stored = prefs.integer(forKey: "petScale")
  return scales.contains(stored) ? stored : 100
}
func petSize(_ scale: Int) -> NSSize {
  let factor = CGFloat(scale) / 100
  return NSSize(width: (108 * factor).rounded(), height: (117 * factor).rounded())
}
class Pet: NSView {
  var badge = 0 { didSet { if oldValue != badge { needsDisplay = true } } }
  var image: NSImage
  var row = 0, frameIndex = 0, start = NSPoint.zero, origin = NSPoint.zero, dragged = false
  init(_ img: NSImage) {
    image = img
    super.init(frame: NSRect(origin: .zero, size: petSize(currentScale)))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: NSRect) {
    if image.size.width == 192 {
      let diameter = bounds.width * 0.8
      let badge = NSRect(
        x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter,
        height: diameter)
      NSColor(calibratedRed: 0.08, green: 0.19, blue: 0.27, alpha: 0.96).setFill()
      NSBezierPath(ovalIn: badge).fill()
      let icon = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "导入宠物")
      icon?.withSymbolConfiguration(.init(paletteColors: [.systemMint]))?.draw(
        in: badge.insetBy(dx: diameter * 0.21, dy: diameter * 0.21))
      return
    }
    image.draw(
      in: bounds,
      from: NSRect(
        x: frameIndex * 192, y: Int(image.size.height) - (row + 1) * 208, width: 192, height: 208),
      operation: .sourceOver, fraction: 1)
    if badge > 0 {
      let text = (badge > 99 ? "99+" : String(badge)) as NSString
      let pointSize = max(10, min(15, bounds.width * 0.1))
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: pointSize, weight: .bold), .foregroundColor: NSColor.white,
      ]
      let size = text.size(withAttributes: attrs)
      let h = ceil(size.height + 5)
      let w = max(h, ceil(size.width + 10))
      let r = NSRect(x: bounds.maxX - w - 3, y: bounds.maxY - h - 3, width: w, height: h)
      let path = NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2)
      NSColor.systemRed.setFill()
      path.fill()
      NSColor.white.setStroke()
      path.lineWidth = 1.5
      path.stroke()
      text.draw(
        at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
    }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    start = NSEvent.mouseLocation
    origin = window!.frame.origin
    dragged = false
  }
  override func mouseDragged(with event: NSEvent) {
    let m = NSEvent.mouseLocation
    let dx = m.x - start.x
    let dy = m.y - start.y
    if hypot(dx, dy) < 3 && !dragged { return }
    dragged = true
    controller.move(NSPoint(x: origin.x + dx, y: origin.y + dy))
  }
  override func mouseUp(with event: NSEvent) {
    if dragged {
      prefs.set(NSStringFromPoint(window!.frame.origin), forKey: "position")
      dragged = false
    } else if image.size.width == 192 {
      controller.importPet()
    } else {
      controller.summary()
    }
  }
  override func rightMouseDown(with event: NSEvent) {
    NSMenu.popUpContextMenu(controller.menu(), with: event, for: self)
  }
}
class Bubble: NSVisualEffectView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func mouseDown(with event: NSEvent) {
    if let d = controller.noticeTarget { controller.jump(d) } else { controller.summary() }
  }
}
class Companion: NSObject {
  let inbox = makePanel(NSSize(width: 344, height: 354)), scroll = NSScrollView()
  var listSignature = "", navigating = false, noticeTarget: Destination?
  let pet: Pet, win: NSPanel, pop = makePanel(NSSize(width: 266, height: 92))
  let header = NSTextField(labelWithString: ""), body = NSTextField(wrappingLabelWithString: "")

  var refreshedAt = [String: Date]()
  var cache = [String: [String: TaskInfo]](), busy = Set<String>(), offline = Set<String>(),
    partial = Set<String>()
  var until = Date.distantPast, cheer = Date.distantPast, ticks = 0
  var availableHosts = [String]()
  var hosts: [String] { ["local"] + (prefs.bool(forKey: "remote") ? availableHosts : []) }
  var tasks: [TaskInfo] {
    hosts.flatMap { h in offline.contains(h) ? [] : Array(cache[h, default: [:]].values) }
  }
  var waiting: Int { destinations.filter { $0.rank < 2 }.count }
  var working: Int { tasks.filter { $0.state == "working" }.count }
  var status: String { "工作中 \(working)   ·   待处理 \(waiting)" }
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  init(_ image: NSImage) {
    pet = Pet(image)
    win = makePanel(pet.frame.size)
    super.init()
    win.contentView = pet
    let card = Bubble(frame: NSRect(origin: .zero, size: pop.frame.size))
    card.material = .popover
    card.state = .active
    card.wantsLayer = true
    card.layer?.cornerRadius = 17
    card.layer?.masksToBounds = true
    header.frame = NSRect(x: 14, y: 58, width: 238, height: 21)
    header.font = .systemFont(ofSize: 13, weight: .semibold)
    header.textColor = .systemTeal
    body.frame = NSRect(x: 14, y: 10, width: 238, height: 44)
    body.font = .systemFont(ofSize: 13)
    body.maximumNumberOfLines = 2
    body.lineBreakMode = .byTruncatingTail
    card.addSubview(header)
    card.addSubview(body)
    pop.contentView = card
    pop.hasShadow = true
    item.button?.image = NSImage(
      systemSymbolName: "pawprint.fill", accessibilityDescription: "Orca Pets")
    item.menu = menu()
    restore()
    win.orderFrontRegardless()
    listenForPlugin()
    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in
      guard let self, self.inbox.isVisible else { return }
      self.hideList()
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(restore), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    poll()

    Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in self.poll() }
    Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { _ in self.tick() }
  }
  @objc func restore() {
    let a = NSScreen.main!.visibleFrame
    move(
      prefs.string(forKey: "position").map { NSPointFromString($0) }
        ?? NSPoint(x: a.maxX - win.frame.width - 48, y: a.minY + 42))
  }
  func move(_ p: NSPoint) {
    let size = win.frame.size
    let center = NSPoint(x: p.x + size.width / 2, y: p.y + size.height / 2)
    let area = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main!).visibleFrame
    let q = clamp(p, size, area)
    win.setFrameOrigin(q)
    if inbox.isVisible { positionList() }
    let bubble = pop.frame.size
    let top = q.y + size.height
    let y = top + bubble.height > area.maxY ? q.y - bubble.height - 4 : top
    pop.setFrameOrigin(clamp(NSPoint(x: q.x + (size.width - bubble.width) / 2, y: y), bubble, area))
  }
  @objc func resizePet(_ sender: NSMenuItem) {
    guard scales.contains(sender.tag) else { return }
    let previous = win.frame
    let size = petSize(sender.tag)
    win.setContentSize(size)
    pet.needsDisplay = true
    move(NSPoint(x: (previous.midX - size.width / 2).rounded(), y: previous.minY))
    prefs.set(sender.tag, forKey: "petScale")
    prefs.set(NSStringFromPoint(win.frame.origin), forKey: "position")
    item.menu = menu()
  }
  func tick() {
    if pop.isVisible && Date() > until { pop.orderOut(nil) }
    let row =
      pet.dragged
      ? 1 : tasks.contains(where: { $0.needs }) ? 3 : Date() < cheer ? 4 : working > 0 ? 7 : 0
    ticks += 1
    if row != pet.row {
      pet.row = row
      pet.frameIndex = 0
    } else if row == 0 && ticks % 2 == 0 {
      return
    } else {
      pet.frameIndex =
        (pet.frameIndex + 1) % [pet.image.size.height == 2288 ? 7 : 6, 8, 8, 4, 5, 8, 6, 6][row]
    }
    pet.needsDisplay = true
  }
  func say(_ title: String, _ text: String, _ seconds: Double = 10, _ target: Destination? = nil) {
    noticeTarget = target
    if inbox.isVisible { return }
    header.stringValue = title
    body.stringValue = text
    until = Date().addingTimeInterval(seconds)
    pop.orderFrontRegardless()
  }
  @objc func openOrca() {
    hideList()
    pop.orderOut(nil)
    NSWorkspace.shared.openApplication(at: orca, configuration: .init())
  }
  var pluginRefreshes = 0
  var scheduledRefresh = false
  var refreshAfterFetch = false
  var displayingMenu = false
  func listenForPlugin() {
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    for action in ["refresh", "menu"] {
      let name = "local.orcapets.desktop." + action
      CFNotificationCenterAddObserver(
        center, Unmanaged.passUnretained(self).toOpaque(),
        { _, observer, event, _, _ in
          guard let observer, let event else { return }
          let receiver = Unmanaged<Companion>.fromOpaque(observer).takeUnretainedValue()
          let key = event.rawValue as String
          DispatchQueue.main.async {
            if key.hasSuffix(".menu") { receiver.showPetMenu() } else { receiver.requestRefresh() }
          }
        }, name as CFString, nil, .deliverImmediately)
    }
  }
  func showPetMenu() {
    guard !displayingMenu else { return }
    displayingMenu = true
    defer { displayingMenu = false }
    win.orderFrontRegardless()
    menu().popUp(positioning: nil, at: NSPoint(x: pet.bounds.midX, y: pet.bounds.midY), in: pet)
  }
  func requestRefresh() {
    guard !scheduledRefresh else { return }
    scheduledRefresh = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
      self.scheduledRefresh = false
      if self.busy.contains("local") {
        self.refreshAfterFetch = true
        return
      }
      self.pluginRefreshes += 1
      self.poll(localOnly: true)
    }
  }
  func poll(localOnly: Bool = false) {
    for h in hosts where (!localOnly || h == "local") && !busy.contains(h) {
      busy.insert(h)
      DispatchQueue.global(qos: .utility).async {
        let result = fetch(h)
        DispatchQueue.main.async { self.receive(h, result) }
      }
    }
  }
  func receive(_ h: String, _ result: Reply.Result?) {
    defer { syncIndicators() }
    busy.remove(h)
    if h == "local" && refreshAfterFetch {
      refreshAfterFetch = false
      requestRefresh()
    }
    guard hosts.contains(h) else { return }
    guard let result else {
      offline.insert(h)
      item.button?.toolTip = "Orca 未连接 · " + h
      return
    }
    if h == "local", let targets = result.hostScope?.omittedHostSelectors {
      let prefix = "--environment "
      let next = targets.compactMap { t -> String? in
        guard let s = t.selector, s.hasPrefix(prefix) else { return nil }
        let name = String(s.dropFirst(prefix.count))
        return !name.isEmpty && name != "local" && !name.hasPrefix("-") ? name : nil
      }
      if next != availableHosts {
        availableHosts = next
        offline = offline.intersection(hosts)
        partial = partial.intersection(hosts)
      }
    }
    offline.remove(h)
    if result.truncated == true { partial.insert(h) } else { partial.remove(h) }
    let first = cache[h] == nil
    let events = result.agents.filter { t in
      guard !first, let id = t.orcaSessionId else { return false }
      let previous = cache[h]?[id]
      if t.needs { return previous?.needs != true }
      return t.state == "done" && t.unread
        && (previous?.state != "done" || previous?.unread != true)
    }.sorted { a, b in a.needs != b.needs ? a.needs : (a.updatedAt ?? 0) > (b.updatedAt ?? 0) }
    var next = [String: TaskInfo]()
    for t in result.agents { if let id = t.orcaSessionId { next[id] = t } }
    refreshedAt[h] = Date()
    cache[h] = next
    item.button?.toolTip = status
    if let t = events.first {
      sidebar.prepare()
      let more = events.count > 1 ? " 等 \(events.count) 条" : ""
      let msg =
        prefs.bool(forKey: "preview")
        ? t.lastAssistantMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : ""
      if !t.needs { cheer = Date().addingTimeInterval(3) }
      say(
        (t.needs ? "需要你处理" : "本轮已结束") + " · " + h + more,
        t.label + (msg.isEmpty ? "" : "\n" + String(msg.prefix(90))), t.needs ? 20 : 12,
        Destination(host: h, task: t))
    } else if first && h == "local" && tasks.contains(where: { $0.needs }) {
      say(status, "点击查看待处理会话")
    }
  }
  func select(_ skin: Skin) throws {
    let next = try skin.load()
    pet.image = next
    pet.frameIndex = 0
    pet.needsDisplay = true
    prefs.set(skin.meta.id, forKey: "skin")
    item.menu = menu()
  }
  @objc func choose(_ sender: NSMenuItem) {
    guard let skin = sender.representedObject as? Skin else { return }
    do { try select(skin) } catch { say("切换失败", error.localizedDescription) }
  }
  @objc func importPet() {
    let picker = NSOpenPanel()
    picker.title = "导入 Codex 宠物"
    picker.prompt = "导入"
    picker.message = "选择 ZIP、含 pet.json 的文件夹或 pet.json 文件"
    picker.canChooseDirectories = true
    picker.canChooseFiles = true
    picker.treatsFilePackagesAsDirectories = true
    picker.level = .modalPanel
    NSApp.activate(ignoringOtherApps: true)
    guard picker.runModal() == .OK, let url = picker.url else { return }
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try Skin.install(url) }
      DispatchQueue.main.async {
        do {
          let skin = try result.get()
          try self.select(skin)
          self.say("已切换宠物", skin.label, 3)
        } catch { self.say("导入失败", error.localizedDescription) }
      }
    }
  }
  @objc func requestFastNavigation() {
    let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
  }
  func menu() -> NSMenu {
    let m = NSMenu()
    func add(_ title: String, _ action: Selector, _ key: String = "") {
      let i = m.addItem(withTitle: title, action: action, keyEquivalent: "")
      i.target = self
      if !key.isEmpty {
        i.representedObject = key
        i.state = prefs.bool(forKey: key) ? .on : .off
      }
    }
    add("查看任务状态", #selector(summary))
    add("打开 Orca", #selector(openOrca))
    if !AXIsProcessTrusted() { add("启用快速跳转…", #selector(requestFastNavigation)) }
    m.addItem(.separator())
    let skins = NSMenu()
    for skin in Skin.all() {
      let i = skins.addItem(withTitle: skin.label, action: #selector(choose(_:)), keyEquivalent: "")
      i.representedObject = skin
      i.target = self
      i.state = skin.meta.id == prefs.string(forKey: "skin") ? .on : .off
    }
    m.addItem(withTitle: "切换宠物", action: nil, keyEquivalent: "").submenu = skins
    add("导入宠物…", #selector(importPet))
    let sizes = NSMenu()
    for value in scales {
      let label = String(value) + (value == 100 ? "%（默认）" : "%")
      let option = sizes.addItem(
        withTitle: label, action: #selector(resizePet(_:)), keyEquivalent: "")
      option.tag = value
      option.target = self
      option.state = value == currentScale ? .on : .off
    }
    m.addItem(withTitle: "宠物大小 · " + String(currentScale) + "%", action: nil, keyEquivalent: "")
      .submenu = sizes
    add("显示回复预览", #selector(toggle(_:)), "preview")
    add("同时监听已配对的远程主机", #selector(toggle(_:)), "remote")
    m.addItem(.separator())
    add("移回主屏", #selector(reset))
    add("退出桌宠", #selector(quit))
    return m
  }
  @objc func toggle(_ sender: NSMenuItem) {
    let k = sender.representedObject as! String
    prefs.set(!prefs.bool(forKey: k), forKey: k)
    item.menu = menu()
    pop.orderOut(nil)
    if inbox.isVisible { drawList() }
    if k == "remote" {
      cache = cache.filter { $0.key == "local" }
      offline = []
      partial = []
      syncIndicators()
      poll()
    }
  }
  @objc func reset() {
    prefs.removeObject(forKey: "position")
    restore()
    win.orderFrontRegardless()
  }
  @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func startup(choices: [Skin] = Skin.all()) -> NSImage {
  let preferred = prefs.string(forKey: "skin") ?? "lulu-capybara"

  for skin in choices.filter({ $0.meta.id == preferred })
    + choices.filter({ $0.meta.id != preferred })
  {
    if let img = try? skin.load() {
      prefs.set(skin.meta.id, forKey: "skin")
      return img
    }
  }
  return NSImage(size: NSSize(width: 192, height: 208))
}
if CommandLine.arguments.contains("--check-bundle") {
  let empty = startup(choices: [])
  precondition(empty.size.width == 192)
  precondition(!safe("../escape") && !safe("/absolute") && safe("assets/sheet.png"))
  let test = Destination(
    host: "local",
    task: TaskInfo(
      workspace: "project", repo: "project", kind: "chat", paneKey: nil, orcaSessionId: "demo",
      state: "done", title: "Test, abc", agent: "codex", lastAssistantMessage: nil, updatedAt: nil))
  precondition(Sidebar.section("5 container\n  7 container\n    8 button (expanded) 收起对话") == "5")
  let row = "19 button Test, abc, Codex, project, 已完成"
  precondition(buttonFor(test, tree: row) == "19")
  precondition(buttonFor(test, tree: row + "\n" + row) == nil)
  precondition(buttonFor(test, tree: row.replacingOccurrences(of: "已完成", with: "已关闭")) == nil)
  precondition(
    buttonFor(test, tree: row.replacingOccurrences(of: "project", with: "another")) == nil)
  testActivity()
  print("Orca Pets checks passed")
  exit(0)
}
let img = startup()
let controller = Companion(img)

app.run()
