import Foundation

// 介面字串：key＝繁中原文（含 %@ %d 佔位），Resources/ui.json 放 en/ja/ko/es 翻譯，找不到就顯示繁中。
// 遊戲內容（角色、情境、結局）不在這裡，在 i18n/<lang>.json（Content）。
enum UI {
  nonisolated(unsafe) static var lang: Lang = .zh
  nonisolated(unsafe) private(set) static var table: [String: [String: String]] = [:]
  static func load(_ url: URL) {
    guard let d = try? Data(contentsOf: url), let t = try? JSONDecoder().decode([String: [String: String]].self, from: d) else { return }
    table = t
  }
  static func missing() -> [String] { table.compactMap { k, v in Lang.allCases.filter { $0 != .zh }.contains { v[$0.rawValue]?.isEmpty ?? true } ? k : nil } }
}
func L(_ key: String, _ args: CVarArg...) -> String {
  let t = UI.lang == .zh ? key : (UI.table[key]?[UI.lang.rawValue] ?? key)
  return args.isEmpty ? t : String(format: t, arguments: args)
}
