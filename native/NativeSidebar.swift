import Cocoa

// Access only from Sidebar.queue. Keep the section, never a conversation button.
final class NativeSidebar {
  private var section: AXUIElement?
  private var owner: AXUIElement?
  private func value(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else {
      return nil
    }
    return result
  }
  private func label(_ e: AXUIElement) -> String {
    for key in ["AXTitle", "AXDescription", "AXValue"] {
      if let s = value(e, key) as? String, !s.isEmpty { return clean(s) }
    }
    return ""
  }
  private func children(_ e: AXUIElement) -> [AXUIElement] {
    value(e, "AXChildren") as? [AXUIElement] ?? []
  }
  func locate() -> AXUIElement? {
    guard AXIsProcessTrusted(),
      let pid = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.stablyai.orca"
      ).first?.processIdentifier
    else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    guard let raw = value(app, "AXMainWindow"), CFGetTypeID(raw) == AXUIElementGetTypeID() else {
      return nil
    }
    let win = raw as! AXUIElement
    if let owner, CFEqual(owner, win), let section, value(section, "AXRole") != nil {
      return section
    }
    var pending = [(win, [AXUIElement]())]
    let deadline = ProcessInfo.processInfo.systemUptime + 0.18
    while let (node, parents) = pending.popLast(), ProcessInfo.processInfo.systemUptime < deadline {
      guard let role = value(node, "AXRole") as? String else { continue }
      if role == "AXButton" && parents.count >= 2
        && ["收起对话", "Collapse conversations"].contains(label(node))
      {
        owner = win
        section = parents[parents.count - 2]
        return section
      }
      if ["AXWindow", "AXGroup", "AXScrollArea", "AXWebArea", "AXSplitGroup"].contains(role),
        parents.count < 28
      {
        for child in children(node).reversed() { pending.append((child, parents + [node])) }
      }
    }
    return nil
  }
  func find(_ dest: Destination) -> AXUIElement? {
    guard let root = locate() else { return nil }
    var buttons = [AXUIElement]()
    var lines = [String]()
    var pending = [root]
    let deadline = ProcessInfo.processInfo.systemUptime + 0.15
    while let node = pending.popLast() {
      guard ProcessInfo.processInfo.systemUptime < deadline,
        let role = value(node, "AXRole") as? String
      else {
        section = nil
        return nil
      }
      if role == "AXButton" {
        lines.append(String(buttons.count) + " button " + label(node))
        buttons.append(node)
      } else if role == "AXGroup" || role == "AXScrollArea" || role == "AXList" {
        pending += children(node)
      }
    }
    guard let key = buttonFor(dest, tree: lines.joined(separator: "\n")), let i = Int(key),
      buttons.indices.contains(i), buttonFor(dest, tree: "0 button " + label(buttons[i])) == "0"
    else { return nil }
    return buttons[i]
  }
  func press(_ dest: Destination) -> Bool {
    guard let button = find(dest) else { return false }
    let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
    return result == .success || result == .cannotComplete
  }
}
