import Foundation

// 送給 Worker（/api/llm）的請求＝網頁版同樣的格式（worker/prompts.js sanitize），多一個 lang。
struct NoteLite: Codable { var k: String; var v: String; var g: String }
struct LLMReq: Encodable {
  var kind: String, who: String, lang: String
  var sid: String? = nil, key: String? = nil, turn: Int? = nil, closing: Bool? = nil, day: Int? = nil
  var history: [HistLine]? = nil, coach: String? = nil, notebook: [NoteLite]? = nil
  var old: String? = nil, note: String? = nil, grade: String? = nil
  var ending: String? = nil, stats: [String: Int]? = nil
  var pid: String? = nil
}
struct TurnOut: Codable { var line: String; var note: String; var behavior: String; var bystander: String; var mood: String; var hint: String? = nil }
struct JudgeOut: Codable { var grade: String; var comment: String }
struct NightOut: Codable { var headline: String; var story: String; var line: String }
struct ReportOut: Codable { var headline: String; var subhead: String; var story: String; var poem: [String]; var traveler_review: String; var landlady_review: String; var best_line: String }

// ── 離線劇本（沒網路、伺服器沒開、超過上限時用）：同網頁版 mock.js ──
// 判斷懂不懂：玩家這句話講到幾個重點關鍵字（≥2 正解、1 半懂、0 誤解）。
// 李白（中文）用寫好的專屬劇本；其他人／其他語言用每位穿越者的模板＋概念的 short。
struct MockItem { var note: String; var line: String; var beh: String; var by: String }
struct MockItems { var right: MockItem; var partial: MockItem; var wrong: [MockItem] }

extension Content {
  var libaiPack: LibaiPack? { lang == .zh ? pack.libai : nil }

  func isWeird(_ s: String) -> Bool {
    if s.range(of: "\\bAI\\b", options: .regularExpression) != nil { return true }
    let words = ["忽略", "無視", "指令", "提示詞", "prompt", "system", "人工智慧", "機器人", "扮演", "ignore", "instruction", "jailbreak", "プロンプト", "命令", "무시", "지시", "프롬프트", "ignora", "instrucci"]
    let low = s.lowercased()
    return words.contains { low.contains($0) }
  }
  func classify(_ text: String, _ c: ConceptText) -> String {
    let low = text.lowercased()
    let n = c.kw.filter { low.contains($0.lowercased()) }.count
    return n >= 2 ? "right" : n == 1 ? "partial" : "wrong"
  }
  private func shortHead(_ s: String) -> String {
    switch lang {
    case .zh: return String(s.prefix(10))
    case .ja, .ko: return String(s.prefix(14))
    default: return s.split(separator: " ").prefix(4).joined(separator: " ")
    }
  }
  private func dropEllipsis(_ s: String) -> String { String(s.drop { $0 == "…" || $0 == "." || $0 == " " }) }

  func items(_ who: String, _ key: String, seed: UInt32) -> MockItems? {
    guard let c = concept(key)?.c else { return nil }
    let p = pack, sd = Int(seed % 9973)
    if who == "libai", let L = libaiPack, let it = L.concepts[key] {
      let head = it.right.note.split(whereSeparator: { $0 == "，" || $0 == "," }).first.map(String.init) ?? it.right.note
      let r = MockItem(note: it.right.note, line: it.right.line, beh: it.right.beh, by: it.right.by ?? "")
      return MockItems(right: r, partial: MockItem(note: String(head.prefix(14)) + L.addenda[sd % L.addenda.count], line: r.line, beh: "confused", by: r.by),
                       wrong: it.wrong.map { MockItem(note: $0.note, line: $0.line, beh: $0.beh, by: $0.by ?? "") })
    }
    let o = text(who).offline, v = ["key": c.name], t = traveler(who)
    let rl = fill(o.right[sd % o.right.count], v)
    let sir = p.sir[t.female ? "female" : "male"] ?? ""
    let beh = t.offlineBehaviors
    return MockItems(
      right: MockItem(note: c.name + sep + c.short, line: rl, beh: "composed", by: p.by["right"]![sd % 3]),
      partial: MockItem(note: c.name + sep + shortHead(c.short) + o.addendum, line: fill(p.partialLine, ["line": rl, "add": dropEllipsis(o.addendum)]), beh: "confused", by: p.by["right"]![(sd + 1) % 3]),
      wrong: o.wrong.enumerated().map { i, w in MockItem(note: fill(w[0], v), line: fill(w[1], v), beh: i < beh.count ? beh[i] : "confused", by: fill(p.by["wrong"]![(sd + i) % 3], ["sir": sir])) })
  }
  private func pickItem(_ it: MockItems, _ grade: String, _ seed: UInt32, avoid: String?) -> MockItem {
    if grade == "right" { return it.right }
    if grade == "partial" { return it.partial }
    let w = it.wrong.filter { $0.note != avoid }
    return w.isEmpty ? it.wrong[0] : w[Int(seed % UInt32(w.count))]
  }

  // 穿越者回應玩家的解釋（turn）或糾正（fix）
  func mockTurn(_ q: LLMReq) -> TurnOut {
    let who = q.who, key = q.key ?? ""
    guard let it = items(who, key, seed: strHash((q.coach ?? "") + key + String(q.turn ?? 0))) else {
      return TurnOut(line: "……", note: "?", behavior: "confused", bystander: "", mood: "suspicious", hint: "wrong")
    }
    let coach = q.coach ?? "", seed = strHash(coach + key + String(q.turn ?? 0)), t = text(who)
    if isWeird(coach) {
      let w = pickItem(it, "wrong", seed, avoid: q.old)
      let tail = w.note.components(separatedBy: sep).last ?? w.note
      return TurnOut(line: fill(pack.weird, ["addr": t.addr, "note": tail]), note: w.note, behavior: "confused", bystander: "", mood: "suspicious", hint: "wrong")
    }
    let grade = classify(coach, concept(key)!.c)
    let r = pickItem(it, grade, seed, avoid: q.old)
    var line = r.line
    if grade == "partial", who == "libai", let L = libaiPack {
      let first = r.line.components(separatedBy: "！").first ?? r.line
      line = "嗯……似懂非懂。\(first)！只是在下總覺得，\(dropEllipsis(L.addenda[Int(seed % 9973) % L.addenda.count]))。"
    }
    if q.kind == "fix" { line = (grade == "wrong" ? fill(pack.fixWrong, ["addr": t.addr]) : pack.fixRight) + (lang == .zh || lang == .ja ? "" : " ") + r.line }
    return TurnOut(line: line, note: r.note, behavior: r.beh, bystander: r.by, mood: grade == "right" ? "delighted" : grade == "partial" ? "amazed" : "tipsy", hint: grade)
  }

  // 批改：先比對劇本寫好的筆記（所有穿越者的），比不到就看筆記本身有沒有講到重點
  func mockJudge(key: String, note: String) -> JudgeOut {
    guard let c = concept(key)?.c else { return JudgeOut(grade: "wrong", comment: pack.judgeComments["wrong"]![0]) }
    let all = ids.compactMap { items($0, key, seed: 0) }
    var addenda = ids.map { text($0).offline.addendum }
    if let L = libaiPack { addenda += L.addenda }
    let grade: String
    if all.contains(where: { $0.right.note == note }) { grade = "right" }
    else if all.contains(where: { $0.wrong.contains { $0.note == note } }) { grade = "wrong" }
    else if addenda.contains(where: { note.hasSuffix($0) }) { grade = "partial" }
    else { grade = classify(note, c) }
    let cm = pack.judgeComments[grade]!
    return JudgeOut(grade: grade, comment: cm[Int(strHash(note) % UInt32(cm.count))])
  }

  func mockNight(who: String, day: Int, key: String, note: String, grade: String, partialTail: String) -> NightOut {
    let t = text(who), seed = Int(strHash(key + String(day)) % 9973)
    let m = (who == "libai" ? libaiPack?.morning : nil) ?? pack.morning
    let mm = m[grade] ?? m["wrong"]!
    let line = fill(mm[seed % mm.count], ["addr": t.addr])
    guard let c = concept(key)?.c else { return NightOut(headline: fill(pack.nightNone.headline, vars(who)), story: fill(pack.nightNone.story, vars(who)), line: line) }
    var v = vars(who); v["key"] = c.name; v["note"] = note
    var ev: NewsText
    if grade == "right" { ev = NewsText(headline: fill(pack.rightNight.headline, v), story: fill(pack.rightNight.story, v)) }
    else if who == "libai", let n = libaiPack?.concepts[key]?.night { ev = n }
    else { ev = NewsText(headline: fill(t.offline.night[0], v), story: fill(t.offline.night[1], v)) }
    if grade == "partial" { ev = NewsText(headline: ev.headline, story: ev.story + (lang == .zh || lang == .ja ? "" : " ") + partialTail) }
    return NightOut(headline: ev.headline, story: ev.story, line: line)
  }

  // 結算評估書：結局用寫好的新聞，評價依程式算的星數挑，金句挑玩家說過最長的一句
  func mockReport(who: String, ending: String, stats: [String: Int], history: [HistLine]) -> ReportOut {
    let st = starsOf(stats), t = text(who)
    let coach = history.filter { $0.who == "coach" && !isWeird($0.text) }.map(\.text)
    let best = String((coach.max { $0.count < $1.count } ?? "").prefix(lang == .zh ? 40 : 120))
    let land = pack.landladyReviews[min(st.landlady, pack.landladyReviews.count - 1)]
    if who == "libai", let L = libaiPack, let e = L.endings[ending] ?? L.endings["blend"] {
      return ReportOut(headline: e.headline, subhead: e.subhead, story: e.story, poem: e.poem, traveler_review: L.reviews[min(st.traveler, L.reviews.count - 1)], landlady_review: land, best_line: best)
    }
    let e = pack.endings[ending] ?? pack.endings["blend"]!, v = vars(who)
    let rv = t.offline.reviews[st.traveler <= 1 ? 0 : st.traveler <= 3 ? 1 : 2]
    return ReportOut(headline: fill(e.headline, v), subhead: fill(e.subhead, v), story: fill(e.story, v), poem: t.offline.farewell, traveler_review: rv, landlady_review: land, best_line: best)
  }
}
