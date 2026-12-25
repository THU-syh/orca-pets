import Cocoa
import ImageIO

let library = base.appendingPathComponent("Pets")
let orcaPets = home.appendingPathComponent("Library/Application Support/Orca/sidekicks/custom")
let fm = FileManager.default
enum PackError: LocalizedError {
  case invalid, dimensions, size
  var errorDescription: String? {
    switch self {
    case .invalid: return "请选择包含一份 pet.json 和对应图片的 Codex 宠物文件夹或 ZIP。"
    case .dimensions: return "需要标准 Codex 动画图集（1536 × 1872 或 1536 × 2288）。"
    case .size: return "文件过大，图集上限为 64 MB。"
    }
  }
}
struct Manifest: Codable {
  let id: String
  var displayName: String?
  var spritesheetPath: String
}
func safe(_ name: String) -> Bool {
  !name.isEmpty && !name.hasPrefix("/")
    && name.components(separatedBy: "/").allSatisfy { !["", ".", ".."].contains($0) }
    && !name.contains(where: { "*?[]\\\n\r\0".contains($0) })
}
func readFile(_ url: URL, _ limit: Int) throws -> Data {
  let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
  guard info.isRegularFile == true, (info.fileSize ?? Int.max) <= limit else {
    throw PackError.size
  }
  return try Data(contentsOf: url)
}
// Read only the selected entries. No archive paths are ever written to disk.
func unzip(_ url: URL, _ name: String?, _ limit: Int) throws -> Data {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
  p.arguments = name.map { ["-p", url.path, $0] } ?? ["-Z1", url.path]
  p.standardInput = FileHandle.nullDevice
  p.standardError = FileHandle.nullDevice
  p.standardOutput = pipe
  p.environment = ["LC_ALL": "en_US.UTF-8"]
  try p.run()
  defer {
    pipe.fileHandleForReading.closeFile()
    if p.isRunning { p.terminate() }
  }
  var bytes = Data()
  while let block = try pipe.fileHandleForReading.read(upToCount: 65536), !block.isEmpty {
    guard bytes.count + block.count <= limit else { throw PackError.size }
    bytes.append(block)
  }
  p.waitUntilExit()
  guard p.terminationStatus == 0 else { throw PackError.invalid }
  return bytes
}
struct Skin {
  let dir: URL
  let meta: Manifest
  var label: String {
    switch meta.id {
    case "lulu-capybara": return "噜噜 · Lulu"
    case "lumei--legeling": return "噜妹 · Lumei"
    default: return String((meta.displayName ?? meta.id).prefix(48))
    }
  }
  static func parse(_ data: Data) throws -> Manifest {
    guard let m = try? JSONDecoder().decode(Manifest.self, from: data), !m.id.isEmpty,
      safe(m.spritesheetPath)
    else { throw PackError.invalid }
    return m
  }
  static func read(_ dir: URL, _ name: String, _ limit: Int) throws -> Data {
    let url = dir.appendingPathComponent(name).resolvingSymlinksInPath()
    guard url.path.hasPrefix(dir.resolvingSymlinksInPath().path + "/") else {
      throw PackError.invalid
    }
    return try readFile(url, limit)
  }
  static func all() -> [Skin] {
    var ids = Set<String>()
    var results = [Skin]()
    for root in [Bundle.main.resourceURL!.appendingPathComponent("Default"), library, orcaPets] {
      let dirs =
        (try? fm.contentsOfDirectory(
          at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
      for dir in dirs.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
        guard let m = try? parse(read(dir, "pet.json", 65536)), ids.insert(m.id).inserted else {
          continue
        }
        results.append(Skin(dir: dir, meta: m))
      }
    }
    return results.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
  }
  static func decode(_ data: Data) throws -> NSImage {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
      props[kCGImagePropertyPixelWidth as String] as? Int == 1536,
      let height = props[kCGImagePropertyPixelHeight as String] as? Int,
      [1872, 2288].contains(height),
      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw PackError.dimensions }
    return NSImage(cgImage: cg, size: NSSize(width: 1536, height: height))
  }
  func load() throws -> NSImage { try Skin.decode(Skin.read(dir, meta.spritesheetPath, 64 << 20)) }
  static func install(_ url: URL) throws -> Skin {
    var dir = url
    var meta: Manifest
    let data: Data
    if url.pathExtension.lowercased() == "zip" && !url.hasDirectoryPath {
      let names = String(decoding: try unzip(url, nil, 1 << 20), as: UTF8.self).components(
        separatedBy: "\n")
      let entries = names.filter {
        !$0.hasPrefix("__MACOSX/") && ($0 == "pet.json" || $0.hasSuffix("/pet.json"))
      }
      guard entries.count == 1, let entry = entries.first, safe(entry) else {
        throw PackError.invalid
      }
      meta = try parse(unzip(url, entry, 65536))
      let image = String(entry.dropLast(8)) + meta.spritesheetPath
      guard names.filter({ $0 == image }).count == 1 else { throw PackError.invalid }
      data = try unzip(url, image, 64 << 20)
    } else {
      if url.lastPathComponent == "pet.json" { dir = url.deletingLastPathComponent() }
      meta = try parse(read(dir, "pet.json", 65536))
      data = try read(dir, meta.spritesheetPath, 64 << 20)
    }
    _ = try decode(data)
    if let existing = all().first(where: { $0.meta.id == meta.id }),
      let stored = try? read(existing.dir, existing.meta.spritesheetPath, 64 << 20), stored == data
    {
      return existing
    }
    let dest = library.appendingPathComponent(
      "\(Int(Date().timeIntervalSince1970*1000))-\(UUID().uuidString)")
    try fm.createDirectory(at: dest, withIntermediateDirectories: true)
    meta.spritesheetPath = "sheet"
    try data.write(to: dest.appendingPathComponent("sheet"), options: .atomic)
    try JSONEncoder().encode(meta).write(
      to: dest.appendingPathComponent("pet.json"), options: .atomic)
    return Skin(dir: dest, meta: meta)
  }
}
