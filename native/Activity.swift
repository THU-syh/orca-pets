import Cocoa
import SQLite3

// A failed lookup is unknown, never a reason to clear a notification.
func readProfile(_ query: String) -> String? {
  let file = home.appendingPathComponent(
    "Library/Application Support/Orca/profiles/local-default/profile-state.db")
  let wal = file.path + "-wal"
  let checkpointed = !FileManager.default.fileExists(atPath: wal)
  let before = try? file.resourceValues(forKeys: [.contentModificationDateKey])
    .contentModificationDate
  let source = checkpointed ? file.absoluteString + "?immutable=1" : file.path
  var db: OpaquePointer?
  defer { sqlite3_close(db) }
  guard sqlite3_open_v2(source, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
  else { return nil }

  var stmt: OpaquePointer?
  defer { sqlite3_finalize(stmt) }
  guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK,
    sqlite3_step(stmt) == SQLITE_ROW,
    let text = sqlite3_column_text(stmt, 0)
  else { return nil }
  if checkpointed {
    guard !FileManager.default.fileExists(atPath: wal), let before,
      before
        == (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    else { return nil }
  }
  return String(cString: text)
}

func activeTab() -> String? {
  readProfile(
    """
    WITH current AS (
      SELECT json_extract(payload,'$') AS work,
        coalesce((SELECT json_extract(payload,'$') FROM profile_state_document_parts
          WHERE domain='workspaceSession' AND part_key='["activeWorkspaceExecutionHostId"]'),'local') AS host
      FROM profile_state_document_parts WHERE domain='workspaceSession' AND part_key='["activeWorktreeId"]'
    ), selected AS (
      SELECT d.payload AS groups, json_extract(g.payload,'$') AS focused
      FROM current c JOIN profile_state_document_parts d
        ON d.domain=CASE WHEN host='local' THEN 'workspaceSession' ELSE 'workspaceSessionsByHostId' END
        AND d.part_key=CASE WHEN host='local' THEN json_array('tabGroups',work) ELSE json_array(host,'tabGroups',work) END
      JOIN profile_state_document_parts g ON g.domain=d.domain
        AND g.part_key=CASE WHEN host='local' THEN json_array('activeGroupIdByWorktree',work) ELSE json_array(host,'activeGroupIdByWorktree',work) END
    )
    SELECT json_extract(j.value,'$.activeTabId') FROM selected s,json_each(s.groups) j
    WHERE json_extract(j.value,'$.id')=s.focused LIMIT 1
    """)
}
extension TaskInfo {
  func visible(in tab: String?) -> Bool {
    guard let tab, !tab.isEmpty, let paneKey else { return false }
    return paneKey.hasPrefix(tab + ":")
  }
}

extension Companion {
  func syncIndicators() {
    let count = waiting
    pet.badge = count
    item.button?.toolTip = status
    if let target = noticeTarget, let id = target.task.orcaSessionId,
      let records = cache[target.host],
      records[id].map({ !$0.included || $0.state != target.task.state })
        ?? true
    {
      pop.orderOut(nil)
      noticeTarget = nil
    }
    if inbox.isVisible { drawList() }
  }
}

struct NativeActivity: Decodable {
  let listed: Bool?
  let unread: Bool?
  let status: String?
  let title: String?
}
struct Marks: Decodable {
  var read: [String: Double]?
  var clear: [String: Double]?
  var manual: [String: Double]?
  static func current() -> Marks? {
    let sql = """
      SELECT json_object('read',json_extract(payload,'$.acknowledgedAgentsByPaneKey'),
        'clear',json_extract(payload,'$.activityClearedAtByPaneKey'),
        'manual',json_extract(payload,'$.manuallyUnreadTurnsByPaneKey'))
      FROM profile_state_documents WHERE domain='ui'
      """
    guard let bytes = readProfile(sql)?.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: bytes)
  }
  func unread(_ pane: String, started: Double) -> Bool {
    guard started > 0, (clear?[pane] ?? 0) < started else { return false }
    return (read?[pane] ?? 0) < started
  }
}
struct PS: Decodable {
  struct Agent: Decodable {
    let activity: NativeActivity?
    let orcaSessionId: String?, state: String?, paneKey: String?, conversationName: String?,
      displayName: String?, agentType: String?, taskTitle: String?, lastAssistantMessage: String?
    let updatedAt: Double?, stateStartedAt: Double?
  }
  struct Workspace: Decodable {
    let repo: String?, displayName: String?
    let agents: [Agent]?
  }
  struct Result: Decodable {
    let worktrees: [Workspace]
    let hostScope: Reply.Scope?
    let truncated: Bool?
  }
  let result: Result
}
func fetch(_ host: String) -> Reply.Result? {
  guard let bytes = cli(["worktree", "ps", "--environment", host, "--limit", "500", "--json"]),
    let report = try? JSONDecoder().decode(PS.self, from: bytes).result
  else { return nil }
  let legacy = report.worktrees.contains {
    ($0.agents ?? []).contains { $0.activity?.unread == nil }
  }
  let marks = Marks.current()
  let viewed =
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.stablyai.orca"
    ? activeTab() : nil
  var rows = [TaskInfo]()
  for w in report.worktrees {
    for a in w.agents ?? [] {
      guard let pane = a.paneKey, let id = a.orcaSessionId else { continue }
      let chat = pane.hasPrefix("structured-agent-session-")
      let title = a.conversationName ?? a.activity?.title ?? a.displayName ?? a.taskTitle
      let state =
        ["working", "waiting", "blocked", "done"].contains(a.activity?.status ?? "")
        ? a.activity?.status : a.state
      var t = TaskInfo(
        workspace: w.displayName, repo: w.repo == "Bots" ? nil : w.repo,
        kind: chat ? "chat" : "terminal", paneKey: pane, orcaSessionId: id, state: state,
        title: title, agent: a.agentType, lastAssistantMessage: a.lastAssistantMessage,
        updatedAt: a.updatedAt)
      if state == "done" && a.activity?.listed != false {
        let time = a.stateStartedAt ?? a.updatedAt ?? 0
        t.unread = a.activity?.unread ?? marks?.unread(pane, started: time) ?? false
        if t.visible(in: viewed) && (marks?.manual?[pane] ?? 0) < time { t.unread = false }
      }
      rows.append(t)
    }
  }
  return Reply.Result(
    hostScope: report.hostScope, agents: rows,
    truncated: report.truncated == true || (legacy && marks == nil))
}
func testActivity() {
  let m = Marks(read: ["read": 100], clear: ["dismissed": 101])
  precondition(!m.unread("read", started: 100))
  precondition(m.unread("read", started: 101))
  precondition(!m.unread("dismissed", started: 100))
  for state in ["working", "blocked", "waiting", "done"] {
    var t = TaskInfo(
      workspace: "w", repo: "w", kind: "chat", paneKey: "tab:leaf", orcaSessionId: "id",
      state: state, title: "Test", agent: "codex", lastAssistantMessage: nil, updatedAt: 10)
    precondition(t.included == (state != "done"))
    t.unread = true
    precondition(t.included)
    precondition(t.visible(in: "tab") && !t.visible(in: "ta"))
    let tree = "1 container Test\n2 container 完成 · 未读\n3 button Test\n4 text w\n5 button 清除通知"
    precondition(buttonFor(Destination(host: "local", task: t), tree: tree) == "3")
  }
  print("Native activity checks passed")
}
