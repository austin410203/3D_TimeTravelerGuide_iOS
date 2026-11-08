import Foundation

// 一局的狀態（存檔格式）＋數值規則。規則和網頁版 public/js/content.js、game.js 一樣：
//   行程 planDays、適應度 adaptOf、結局 endingOf、星數 starsOf、夜晚挑筆記 pickNight。數值全在程式，LLM 只說台詞、寫筆記、寫新聞。

struct Note: Codable, Identifiable, Equatable {
  var k: String, v: String, g: String, c: String, nid: String, sid: String, day: Int, fixes: Int
  var id: String { k }
}
// 對話紀錄的一則：coach（玩家）／traveler（穿越者）／by（路人）／note（筆記卡）／sys（旁白）
struct ChatMsg: Codable, Identifiable, Equatable {
  var id: String = UUID().uuidString
  var who: String
  var text: String = ""
  var mood: String = ""
  var name: String = ""
  var nid: String = ""
  var k: String = ""
  var v: String = ""
  var fix: Bool = false
}
struct HistLine: Codable, Equatable { var who: String; var text: String }
struct FxChange: Codable, Equatable { var k: String; var d: Int }
struct Night: Codable, Equatable { var day: Int; var key: String; var note: String; var grade: String; var headline: String; var story: String; var line: String; var fx: [FxChange] }
struct Stars: Codable, Equatable { var traveler: Int; var landlady: Int }
struct Report: Codable, Identifiable, Equatable {
  var type: String, who: String, lang: String
  var headline: String, subhead: String, story: String, poem: [String]
  var traveler_review: String, landlady_review: String, best_line: String
  var stats: [String: Int], stars: Stars
  var no: Int, date: String, notes: Int, right: Int, fixes: Int
  var id: Int { no }
}
// phase：morning（看行程）→ scene（情境中）→ sceneEnd → bedtime → night → ending → done
struct Run: Codable, Equatable {
  var who: String
  var plan: [[String]]
  var day = 1, si = 0, turn = 0
  var phase = "morning"
  var stats: [String: Int]
  var ap: Int
  var notebook: [Note] = []
  var hist: [HistLine] = []
  var chat: [ChatMsg] = []
  var script: [HistLine] = []
  var nights: [Night] = []
  var usedNight: [String] = []
  var asked: [String: Bool] = [:]
  var ending: Report? = nil
  var started: Double
  var turns = 0, fixes = 0
}
struct Totals: Codable, Equatable { var runs = 0; var endings: [String: Int] = [:]; var reports: [Report] = [] }

// 小型可重現亂數（測試用固定種子；遊戲用系統亂數）
struct SeededRNG: RandomNumberGenerator {
  var s: UInt64
  init(_ seed: UInt64) { s = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
  mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}
// 同網頁版 mock.js 的 hash（給離線劇本挑台詞）
func strHash(_ s: String) -> UInt32 { var h: UInt32 = 0; for u in s.unicodeScalars { h = h &* 31 &+ u.value }; return h }

extension Content {
  // 第 1 天＝手機＋專屬一、第 2 天＝專屬二＋共用、第 3 天＝共用＋面試（共用 6 選 2）
  func planDays<R: RandomNumberGenerator>(_ who: String, rng: inout R) -> [[String]] {
    let pool = game.sharedPool.shuffled(using: &rng)
    let sig = game.scenarios.filter { $0.owner == who }.map(\.id)
    if sig.count < 2 { return [["phone", pool[0]], [pool[1], pool[2]], [pool[3], "interview"]] }
    return [["phone", sig[0]], [sig[1], pool[0]], [pool[1], "interview"]]
  }
  func freshRun<R: RandomNumberGenerator>(_ who: String, rng: inout R, now: Double) -> Run {
    Run(who: who, plan: planDays(who, rng: &rng), stats: game.start, ap: game.apPerDay, started: now)
  }
  // 適應度＝筆記正確比例（正解 1、半懂 0.5、誤解 0），只算已批改的
  func adaptOf(_ nb: [Note]) -> Int {
    let g = nb.filter { !$0.g.isEmpty }
    guard !g.isEmpty else { return 0 }
    return Int((100 * g.reduce(0.0) { $0 + (game.gradeScore[$1.g] ?? 0) } / Double(g.count)).rounded())
  }
  func allStats(_ r: Run) -> [String: Int] { var s = r.stats; s["adapt"] = adaptOf(r.notebook); return s }
}

// 報警 ≥65 回古代 → 爆紅 ≥60 且適應 ≥50 網紅 → 爆紅 ≥45 行為藝術家 → 適應 ≥55 融入 → 其他回古代
func endingOf(_ st: [String: Int]) -> String {
  let police = st["police"] ?? 0, viral = st["viral"] ?? 0, adapt = st["adapt"] ?? 0
  if police >= 65 { return "history" }
  if viral >= 60 && adapt >= 50 { return "influencer" }
  if viral >= 45 { return "artist" }
  if adapt >= 55 { return "blend" }
  return "history"
}
func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }   // 同 JS Math.round
func starsOf(_ st: [String: Int]) -> Stars {
  let a = Double(st["adapt"] ?? 0), f = Double(st["favor"] ?? 50), p = Double(st["police"] ?? 0)
  return Stars(traveler: max(0, min(5, jsRound(a / 20))), landlady: max(0, min(5, jsRound((f - p * 0.6) / 18))))
}
// 夜晚挑哪一條筆記：權重 誤解 5、半懂 3、正解 1，今天寫的加倍，用過的不再用
func pickNight(_ nb: [Note], used: [String], day: Int, r: Double) -> Note? {
  var cand = nb.filter { !$0.g.isEmpty && !used.contains($0.k) }
  if cand.isEmpty { cand = nb.filter { !$0.g.isEmpty } }
  guard !cand.isEmpty else { return nil }
  let w: (Note) -> Double = { e in (["wrong": 5.0, "partial": 3.0, "right": 1.0][e.g] ?? 1) * (e.day == day ? 2 : 1) }
  var t = r * cand.reduce(0) { $0 + w($1) }
  for e in cand { t -= w(e); if t <= 0 { return e } }
  return cand.last
}
func clamp100(_ v: Int) -> Int { max(0, min(100, v)) }
