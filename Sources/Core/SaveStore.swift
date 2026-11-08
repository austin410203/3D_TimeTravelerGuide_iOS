import Foundation

// 存檔（公司規則：自動存檔、3 個欄位、匯出／匯入 .json、最近遊玩紀錄＝評估書清單 totals.reports）
// 每個欄位一個 JSON 檔：<dir>/slot<n>.json ＝ { run, totals }；目前用哪個欄位記在 <dir>/meta.json
struct SlotFile: Codable { var game = "TimeTravelerGuide"; var v = 1; var run: Run?; var totals: Totals }
struct SaveMeta: Codable { var slot = 1; var pid = "" }

final class SaveStore {
  let dir: URL
  static let slots = 3
  private(set) var meta = SaveMeta()
  init(dir: URL) {
    self.dir = dir
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    if let d = try? Data(contentsOf: dir.appendingPathComponent("meta.json")), let m = try? JSONDecoder().decode(SaveMeta.self, from: d) { meta = m }
    if meta.pid.isEmpty { meta.pid = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(20).description; writeMeta() }
  }
  var slot: Int { meta.slot }
  var pid: String { meta.pid }
  private func url(_ n: Int) -> URL { dir.appendingPathComponent("slot\(n).json") }
  private func writeMeta() { if let d = try? JSONEncoder().encode(meta) { try? d.write(to: dir.appendingPathComponent("meta.json"), options: .atomic) } }

  func load(_ n: Int? = nil) -> SlotFile {
    guard let d = try? Data(contentsOf: url(n ?? slot)), let f = try? JSONDecoder().decode(SlotFile.self, from: d) else { return SlotFile(run: nil, totals: Totals()) }
    return f
  }
  func save(run: Run?, totals: Totals) {
    if let d = try? JSONEncoder().encode(SlotFile(run: run, totals: totals)) { try? d.write(to: url(slot), options: .atomic) }
  }
  func use(_ n: Int) { meta.slot = max(1, min(Self.slots, n)); writeMeta() }
  func clear(_ n: Int) { try? FileManager.default.removeItem(at: url(n)) }
  func modified(_ n: Int) -> Date? { (try? FileManager.default.attributesOfItem(atPath: url(n).path))?[.modificationDate] as? Date }
  // 匯出：目前欄位的 JSON（給分享面板存成檔案）
  func exportData() -> Data? { let f = load(); let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return try? e.encode(f) }
  // 匯入：檢查是這款遊戲的存檔才寫進目前欄位
  @discardableResult func importData(_ d: Data) -> Bool {
    guard let f = try? JSONDecoder().decode(SlotFile.self, from: d), f.game == "TimeTravelerGuide" else { return false }
    save(run: f.run, totals: f.totals); return true
  }
}
