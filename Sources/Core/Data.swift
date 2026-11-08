import Foundation

// 遊戲資料：網頁版（Gaming/TimeTravelerGuide）是正本，tools/sync_web.py 把下面兩種檔案複製進 Resources/：
//   data/game.json   不分語言的結構和數值（tools/export_i18n.mjs 產生）
//   i18n/<lang>.json 所有文字（zh 正本＋en/ja/ko/es 翻譯；zh 多一個 libai 區塊＝李白中文專屬離線劇本）
// 這個資料夾只用 Foundation，Linux 的 Docker 也能編譯測試（tools/core_test.sh）。

enum Lang: String, CaseIterable, Codable { case zh, en, ja, ko, es
  // 依手機的第一個偏好語言：zh → 繁中、ja／ko／es → 該語言、其他 → 英文（公司規則）
  static func fromPreferred(_ langs: [String]) -> Lang {
    let p = (langs.first ?? "en").lowercased()
    if p.hasPrefix("zh") { return .zh }
    if p.hasPrefix("ja") { return .ja }
    if p.hasPrefix("ko") { return .ko }
    if p.hasPrefix("es") { return .es }
    return .en
  }
  var native: String { ["zh": "繁體中文", "en": "English", "ja": "日本語", "ko": "한국어", "es": "Español"][rawValue]! }
}

struct VoiceData: Decodable { let pitch: Double; let rate: Double }
struct TravelerData: Decodable { let id, gender, ageBand: String; let poet: Bool; let voice: VoiceData; let offlineBehaviors: [String]
  var female: Bool { gender == "female" }
}
struct ScenarioData: Decodable { let id: String; let owner: String?; let icon: String; let concepts: [String] }

struct GameData: Decodable {
  let days, turns, apPerDay: Int
  let start: [String: Int], cap: [String: Int]
  let behaviors, moods, grades: [String]
  let behaviorFx, gradeFx, nightFx: [String: [String: Int]]
  let gradeScore: [String: Double]
  let endings: [String], sharedPool: [String]
  let travelers: [TravelerData], scenarios: [ScenarioData]
}

struct OfflineText: Decodable { let right: [String]; let wrong: [[String]]; let addendum: String; let night: [String]; let reviews: [String]; let farewell: [String] }
struct TravelerText: Decodable {
  let name, title, era, eraShort, home, group, label, he, addr, blurb, morning: String
  let quips: [String]; let farewellLabel: String
  let lines: [String: [String]]; let offline: OfflineText
}
struct ConceptText: Decodable { let name, short: String; let kw: [String] }
struct ScenarioText: Decodable { let title, place, bystander, situation: String; let open: String?; let ask2: String?; let concepts: [String: ConceptText] }
struct EndingText: Decodable { let name, headline, subhead, story: String }
struct NewsText: Codable { let headline, story: String }
struct NightNoneText: Decodable { let headline, story, line: String }
struct ItemText: Decodable { let note, line, beh: String; let by: String? }
struct LibaiConcept: Decodable { let right: ItemText; let wrong: [ItemText]; let night: NewsText? }
struct LibaiEnding: Decodable { let headline, subhead, story: String; let poem: [String] }
struct LibaiPack: Decodable { let concepts: [String: LibaiConcept]; let endings: [String: LibaiEnding]; let morning: [String: [String]]; let reviews: [String]; let addenda: [String] }

struct Pack: Decodable {
  let lang: String
  let travelers: [String: TravelerText]
  let scenarios: [String: ScenarioText]
  let endings: [String: EndingText]
  let rightNight: NewsText
  let landladyReviews: [String]
  let morning, by, judgeComments: [String: [String]]
  let sir: [String: String]
  let weird, fixWrong, fixRight, partialLine, askBystander, askAgain: String
  let behaviors, grades, moods, stats: [String: String]
  let reviewerTraveler, reviewerLandlady: String
  let nightNone: NightNoneText
  let libai: LibaiPack?
}

// 載入好的資料（一個語言）
final class Content {
  let game: GameData
  let pack: Pack
  let lang: Lang
  let ids: [String]
  init(game: GameData, pack: Pack, lang: Lang) { self.game = game; self.pack = pack; self.lang = lang; ids = game.travelers.map(\.id) }

  static func load(dir: URL, lang: Lang) throws -> Content {
    let dec = JSONDecoder()
    let g = try dec.decode(GameData.self, from: Data(contentsOf: dir.appendingPathComponent("data/game.json")))
    let p = try dec.decode(Pack.self, from: Data(contentsOf: dir.appendingPathComponent("i18n/\(lang.rawValue).json")))
    return Content(game: g, pack: p, lang: lang)
  }

  func traveler(_ id: String) -> TravelerData { game.travelers.first { $0.id == id } ?? game.travelers[0] }
  func text(_ id: String) -> TravelerText { pack.travelers[id] ?? pack.travelers["libai"]! }
  func scenario(_ id: String) -> ScenarioData { game.scenarios.first { $0.id == id } ?? game.scenarios[0] }
  func stext(_ id: String) -> ScenarioText { pack.scenarios[id]! }
  // 概念 key（中文，全遊戲唯一）→ 情境＋當地語言的名稱／說明／關鍵字
  func concept(_ key: String) -> (s: ScenarioData, c: ConceptText)? {
    guard let s = game.scenarios.first(where: { $0.concepts.contains(key) }), let c = pack.scenarios[s.id]?.concepts[key] else { return nil }
    return (s, c)
  }
  func cname(_ key: String) -> String { concept(key)?.c.name ?? key }
  // 情境的開場白／第二題：專屬情境用情境本身的 open／ask2，共用情境用每位穿越者自己的台詞
  func lines(_ who: String, _ sid: String) -> [String] {
    let st = stext(sid)
    if let o = st.open, let a = st.ask2 { return [o, a] }
    return text(who).lines[sid] ?? ["", ""]
  }
  func vars(_ who: String) -> [String: String] {
    let t = text(who); return ["name": t.name, "he": t.he, "addr": t.addr, "label": t.label, "home": t.home, "era": t.eraShort]
  }
  // 筆記「名稱：內容」的分隔符號
  var sep: String { lang == .zh || lang == .ja ? "：" : ": " }
}

// {佔位符} 換成值；沒有的換成空字串（同網頁版 fill）
func fill(_ tpl: String, _ v: [String: String]) -> String {
  var out = "", i = tpl.startIndex
  while i < tpl.endIndex {
    if tpl[i] == "{", let close = tpl[i...].firstIndex(of: "}") {
      let name = String(tpl[tpl.index(after: i)..<close])
      if !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) { out += v[name] ?? ""; i = tpl.index(after: close); continue }
    }
    out.append(tpl[i]); i = tpl.index(after: i)
  }
  return out
}
