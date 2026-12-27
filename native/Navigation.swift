import Cocoa

struct Destination {
  let host: String
  let task: TaskInfo
  var rank: Int { task.needs ? 0 : task.state == "done" ? 1 : 2 }
  var state: String {
    rank == 0 ? (task.state == "blocked" ? "需处理" : "待回复") : rank == 1 ? "完成未读" : "进行中"
  }
  var color: NSColor { rank == 0 ? .systemOrange : rank == 1 ? .systemRed : .systemTeal }
  var source: String {
    [host == "local" ? "本机" : host, task.workspace, task.agent].compactMap { $0 }.joined(
      separator: " · ")
  }
  var workspaceLabels: [String] {
    guard let space = task.workspace else { return [] }
    guard let repo = task.repo, repo != space else { return [space] }
    return [repo + " · " + space, space]
  }
}

func cliJSON(_ args: [String]) -> [String: Any]? {
  guard let bytes = cli(args + ["--json"]),
    let obj = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
    obj["ok"] as? Bool == true
  else { return nil }
  return obj["result"] as? [String: Any]
}
func clean(_ s: String) -> String {
  s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}
func buttonFor(_ dest: Destination, tree: String) -> String? {
  let t = dest.task
  guard let title = t.title, !title.isEmpty, let agent = t.agent else { return nil }
  let lines = tree.components(separatedBy: "\n").map { clean($0) }
  let keys = dest.workspaceLabels.map {
    clean(title + ", " + agent + ", " + $0 + ", ").lowercased() + " "
  }
  var matches = [String]()
  for line in lines {
    let parts = line.split(separator: " ", maxSplits: 2)
    guard parts.count == 3, Int(parts[0]) != nil, parts[1] == "button" else { continue }
    let label = String(parts[2]).lowercased()
    if keys.contains(where: { label.hasPrefix($0) }) && !label.hasSuffix(", 已关闭")
      && !label.hasSuffix(", closed")
    {
      matches.append(String(parts[0]))
    }
  }
  if matches.isEmpty {
    for i in lines.indices where i >= 2 {
      let tokens = lines[i].split(separator: " ", maxSplits: 2)
      guard tokens.count == 3, Int(tokens[0]) != nil, tokens[1] == "button",
        tokens[2] == clean(title),
        lines[i - 2].hasSuffix(" container " + clean(title)), lines[i - 1].contains(" container ")
      else { continue }
      let section = lines.dropFirst(i + 1).prefix(12).prefix {
        !$0.hasSuffix(" container") && !$0.contains("button 将对话标记")
          && !$0.contains("button Mark conversation")
      }
      let labels = section.filter { $0.contains(" text ") }.map {
        String($0.split(separator: " ", maxSplits: 2).last ?? "")
      }
      guard let space = t.workspace,
        labels.contains(space) || (t.repo == space && labels.contains(space))
      else { continue }
      if let repo = t.repo, repo != space && !labels.contains(repo) { continue }
      matches.append(String(tokens[0]))
    }
  }
  if matches.count == 1 { return matches[0] }
  if matches.isEmpty && t.repo == nil && dest.host == "local" && t.workspace == title {
    for (i, line) in lines.enumerated()
    where i > 0 && line.contains(" button ")
      && (line.contains(" button 主聊天 · ") || line.contains(" button Home chat · "))
    {
      let prev = lines[i - 1]
      if ["折叠 ", "Collapse "].contains(where: { prev.hasSuffix("button (expanded) " + $0 + title) })
      {
        matches.append(String(line.prefix(while: { $0.isNumber })))
      }
    }
  }
  return matches.count == 1 ? matches[0] : nil
}

func navigate(_ dest: Destination, cached: [TaskInfo]? = nil) -> String? {
  let host = dest.host
  let t = dest.task
  guard let id = t.orcaSessionId, let live = cached ?? fetch(host)?.agents else {
    return "无法连接 " + host
  }
  guard let match = live.first(where: { $0.orcaSessionId == id && $0.paneKey == t.paneKey }) else {
    return "会话已关闭或位置已变化，请刷新后重试"
  }
  if match.kind == "terminal" {
    let list = cliJSON(["terminal", "list", "--environment", host, "--worktree", "all"])
    guard let terminals = list?["terminals"] as? [[String: Any]],
      let row = terminals.first(where: { term in
        guard let a = term["tabId"] as? String, let b = term["leafId"] as? String else {
          return false
        }
        return a + ":" + b == match.paneKey
      }), let handle = (row["handle"] ?? row["terminal"]) as? String
    else { return "找不到该终端" }
    let result = cliJSON(["terminal", "switch", "--environment", host, "--terminal", handle])
    return (result?["focus"] as? [String: Any])?["navigated"] as? Bool == true ? nil : "终端未能切换"
  }
  guard match.kind == "chat", let title = match.title, !title.isEmpty else { return "会话缺少可用标题" }
  guard
    live.filter({
      $0.title == title && $0.agent == match.agent && $0.workspace == match.workspace
        && $0.repo == match.repo
    }).count == 1
  else { return "存在同名对话，请先在 Orca 区分标题" }
  return sidebar.select(Destination(host: host, task: match))
}

// Keep only the sidebar container, never a task button index or conversation text.
final class Sidebar {
  let queue = DispatchQueue(label: "local.orcapets.navigation", qos: .userInitiated)
  private let flags = [
    "--app", "com.stablyai.orca", "--session", "pets-" + UUID().uuidString, "--no-screenshot",
  ]
  private var root: String?
  private var window: Int?
  private var process: pid_t?
  private let native = NativeSidebar()
  private func checkProcess() {
    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca")
      .first?.processIdentifier
    if process != pid {
      root = nil
      window = nil
      process = pid
    }
  }
  static func section(_ tree: String) -> String? {
    let lines = tree.components(separatedBy: "\n")
    for (i, line) in lines.enumerated() where i > 0 && clean(line).hasSuffix(" 活动") {
      let parent = clean(lines[i - 1]).split(separator: " ")
      if parent.count == 2, parent[1] == "container", Int(parent[0]) != nil {
        return String(parent[0])
      }
    }
    for (i, line) in lines.enumerated() where i >= 2 {
      let name = clean(line)
      if name.hasSuffix(" button (expanded) 收起对话")
        || name.lowercased().hasSuffix(" button (expanded) collapse conversations")
      {
        let parent = clean(lines[i - 2]).split(separator: " ")
        if parent.count == 2, parent[1] == "container", Int(parent[0]) != nil {
          return String(parent[0])
        }
      }
    }
    return nil
  }
  private func read(_ subtree: Bool) -> (String, Int)? {
    var args = ["computer", "get-app-state"] + flags
    if subtree {
      guard let root, let window else { return nil }
      args += ["--window-id", String(window), "--element-index", root]
    }
    guard let snapshot = cliJSON(args)?["snapshot"] as? [String: Any],
      let win = (snapshot["window"] as? [String: Any])?["id"] as? Int,
      let tree = snapshot["treeText"] as? String
    else { return nil }
    let section = Self.section(tree)
    if subtree && (section != root || win != window) { return nil }
    self.window = win
    self.root = section
    return (tree, win)
  }
  func prepare() {
    queue.async {
      self.checkProcess()
      if self.native.locate() != nil { return }
      if self.root == nil { _ = self.read(false) }
    }
  }
  func select(_ target: Destination) -> String? {
    if native.press(target) { return nil }
    checkProcess()
    var selected: (String, Int)?
    if let (tree, win) = read(true), let i = buttonFor(target, tree: tree) { selected = (i, win) }
    if selected == nil {
      guard let (tree, win) = read(false) else { return "无法读取 Orca 界面，请检查电脑使用权限" }
      guard let i = buttonFor(target, tree: tree) else { return "请展开 Orca 侧栏的对话列表，确认标题唯一" }
      selected = (i, win)
    }
    guard let (index, win) = selected,
      cliJSON(
        ["computer", "click"] + flags + ["--window-id", String(win), "--element-index", index])
        != nil
    else {
      root = nil
      return "Orca 界面已变化，请再试一次"
    }
    return nil
  }
}
let sidebar = Sidebar()
