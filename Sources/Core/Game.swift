import Foundation
import Observation

// 遊戲流程（同網頁版 public/js/game.js）：一局 3 天；每天早上看行程 → 2 個情境（每個情境解釋 2 件事）→ 睡前糾正筆記 → 夜晚新聞 → 第 3 晚之後結局＋評估書。
// UI 只看這個物件的狀態、呼叫這裡的動作；聲音／震動透過 hooks（App 那邊接 AVFoundation，Linux 測試就是空的）。

// LLM：live 有設定就先問 Worker（失敗、超過上限、沒網路 → 改用離線劇本），沒設定就直接用離線劇本
private struct Wrap<U: Decodable>: Decodable { let ok: Bool; let data: U? }

@MainActor final class Brain {
  let content: Content
  var live: ((LLMReq) async -> Data?)? = nil      // 回傳 Worker 的 {ok, data} JSON
  var liveOK = false                               // 這一局有沒有成功連上
  var fast = false
  var pid = "anon"
  init(_ c: Content) { content = c }

  private func call<T: Decodable>(_ q: LLMReq, _ t: T.Type) async -> T? {
    guard let live else { return nil }
    var q = q; q.pid = pid
    guard let d = await live(q) else { return nil }
    guard let w = try? JSONDecoder().decode(Wrap<T>.self, from: d), w.ok, let v = w.data else { return nil }
    liveOK = true
    return v
  }
  private func thinkPause() async { try? await Task.sleep(nanoseconds: fast ? 20_000_000 : 450_000_000) }
  func turn(_ q: LLMReq) async -> TurnOut { if let v = await call(q, TurnOut.self) { return v }; await thinkPause(); return content.mockTurn(q) }
  func judge(_ q: LLMReq) async -> JudgeOut { if let v = await call(q, JudgeOut.self) { return v }; return content.mockJudge(key: q.key ?? "", note: q.note ?? "") }
  func night(_ q: LLMReq) async -> NightOut {
    if let v = await call(q, NightOut.self) { return v }
    return content.mockNight(who: q.who, day: q.day ?? 1, key: q.key ?? "", note: q.note ?? "", grade: q.grade ?? "wrong", partialTail: L("還好這次沒有鬧太大。"))
  }
  func report(_ q: LLMReq) async -> ReportOut {
    if let v = await call(q, ReportOut.self), v.poem.count == 2 { return v }
    return content.mockReport(who: q.who, ending: q.ending ?? "blend", stats: q.stats ?? [:], history: q.history ?? [])
  }
}

struct Hooks {
  var speak: @MainActor (String, String) async -> Void = { _, _ in }   // (台詞, 誰) 排隊播完才回來
  var stopSpeaking: @MainActor () -> Void = {}
  var sfx: @MainActor (String) -> Void = { _ in }                    // stamp gong chime page blip
  var saved: @MainActor () -> Void = {}
}

@MainActor @Observable final class Game {
  var content: Content
  var brain: Brain
  var hooks = Hooks()
  let saves: SaveStore
  var fast = false

  var run: Run? = nil
  var totals = Totals()
  var busy = false
  var fixing: String? = nil
  var thinking = false
  // 舞台（約半個螢幕）只放「現在」
  var sayText = ""
  var mood = "idle"
  var stageNote: ChatMsg? = nil
  var byLine: (name: String, text: String)? = nil
  var fxFlash: (why: String, changes: [FxChange], n: Int)? = nil
  var nightView: Night? = nil
  var nightThinking = false
  var endingView: Report? = nil
  var endingThinking = false
  var showBook = false
  var showLog = false
  private var pending: [Task<Void, Never>] = []
  private var quipI = 0
  private var fxN = 0
  // 換了一局（重選、讀檔、換語言）就 +1：等網路回來時發現局已經換掉，就什麼都不做（避免寫到別局或 nil 閃退）
  private(set) var epoch = 0
  private func alive(_ ep: Int) -> Bool { ep == epoch && run != nil }

  init(content: Content, saves: SaveStore) {
    self.content = content; self.saves = saves; brain = Brain(content)
    run = saves.load().run; totals = saves.load().totals
  }
  // 換語言／換存檔欄位後重新讀
  func reload(content c: Content? = nil) {
    if let c { content = c; let live = brain.live; brain = Brain(c); brain.live = live; brain.fast = fast; brain.pid = saves.pid }
    let s = saves.load(); run = s.run; totals = s.totals; endingView = nil; nightView = nil; fixing = nil; busy = false
    epoch += 1; thinking = false; nightThinking = false; endingThinking = false
  }

  var T: TravelerText { content.text(run?.who ?? "libai") }
  var who: String { run?.who ?? "libai" }
  var sid: String { guard let r = run else { return "phone" }; return r.plan[r.day - 1][r.si] }
  var scenario: ScenarioData { content.scenario(sid) }
  var stext: ScenarioText { content.stext(sid) }
  var curKey: String { scenario.concepts[max(0, (run?.turn ?? 1) - 1)] }
  var curConcept: ConceptText { content.concept(curKey)!.c }
  var stats: [String: Int] { run.map { content.allStats($0) } ?? [:] }
  var inProgress: Bool { run.map { $0.phase != "done" } ?? false }
  var canTalk: Bool { guard let r = run else { return false }; return (r.phase == "scene" || fixing != nil) && !busy }

  private func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: (fast ? min(ms, 20) : ms) * 1_000_000) }
  func persist() { saves.save(run: run, totals: totals) }

  // ── 數值 ──
  @discardableResult func applyFx(_ fx: [String: Int], cap: Bool = true, why: String = "") -> [FxChange] {
    guard var r = run else { return [] }
    var shown: [FxChange] = []
    for k in ["viral", "favor", "police"] {
      var d = fx[k] ?? 0
      if cap, let c = content.game.cap[k] { d = max(-c, min(c, d)) }
      let before = r.stats[k] ?? 0
      r.stats[k] = clamp100(before + d)
      let real = (r.stats[k] ?? 0) - before
      if real != 0 { shown.append(FxChange(k: k, d: real)) }
    }
    run = r
    if !shown.isEmpty { fxN += 1; fxFlash = (why, shown, fxN) }
    return shown
  }

  // ── 對話紀錄 ──
  func addMsg(_ m: ChatMsg, save: Bool = true) {
    guard run != nil else { return }
    if save {
      run!.chat.append(m); if run!.chat.count > 40 { run!.chat.removeFirst() }
      if (m.who == "coach" || m.who == "traveler"), !m.text.isEmpty { run!.script.append(HistLine(who: m.who, text: m.text)); if run!.script.count > 60 { run!.script.removeFirst() } }
    }
    switch m.who {
    case "traveler": sayText = m.text
    case "by": byLine = (m.name, m.text)
    case "note": stageNote = m
    default: break
    }
  }
  func say(_ text: String, mood m: String = "", save: Bool = true) async {
    addMsg(ChatMsg(who: "traveler", text: text, mood: m), save: save)
    mood = faceOf(m)
    await hooks.speak(text, who)
  }
  func faceOf(_ m: String) -> String { ["amazed": "amazed", "delighted": "delighted", "suspicious": "suspicious", "offended": "suspicious", "tipsy": "tipsy", "moved": "moved"][m] ?? "idle" }
  func stageClear() { sayText = ""; stageNote = nil; byLine = nil; mood = "idle" }
  func note(_ k: String) -> Note? { run?.notebook.first { $0.k == k } }

  // ── 開局 ──
  func pick(_ id: String) {
    var g = SystemRandomNumberGenerator()
    run = content.freshRun(id, rng: &g, now: Date().timeIntervalSince1970)
    stageClear(); fixing = nil; busy = false; endingView = nil; nightView = nil
    epoch += 1; thinking = false; nightThinking = false; endingThinking = false
    persist()
    Task { await resume() }
  }
  func pickSeeded(_ id: String, seed: UInt64) {
    var g = SeededRNG(seed)
    run = content.freshRun(id, rng: &g, now: 0)
    stageClear(); fixing = nil; busy = false
    epoch += 1; thinking = false; nightThinking = false; endingThinking = false
    persist()
  }
  // 從存檔繼續：依 phase 回到該畫面
  func resume() async {
    guard let r = run else { return }
    stageClear()
    if let last = r.chat.last(where: { $0.who == "traveler" }) { sayText = last.text; mood = faceOf(last.mood) }
    if let n = r.chat.last(where: { $0.who == "note" }) { stageNote = n }
    switch r.phase {
    case "scene" where r.turn == 0: await startScene()
    case "night": await goNight()
    case "ending": await showEnding()
    case "done": endingView = r.ending
    default: break
    }
  }
  var morningLine: String {
    guard let r = run else { return "" }
    if r.day == 1 { return T.morning }
    if let l = r.nights.last?.line, !l.isEmpty { return l }
    return String(format: L("%@早！今天又要帶我見識什麼？"), T.addr)
  }

  // ── 情境 ──
  func startScene() async {
    guard let r0 = run, r0.phase != "scene" || r0.turn == 0 else { return }   // 連按「出發」只開一次
    run!.phase = "scene"; run!.turn = 1; run!.hist = []
    stageClear()
    if run!.si == 0 { addMsg(ChatMsg(who: "sys", text: String(format: L("── 第 %d 天 ──"), run!.day))) }
    addMsg(ChatMsg(who: "sys", text: stext.place + content.sep + fill(stext.situation, content.vars(who))))
    persist()
    let open = content.lines(who, sid)[0]
    run!.hist.append(HistLine(who: "traveler", text: open))
    await say(open)
    persist()
  }
  private var nbLite: [NoteLite] { (run?.notebook ?? []).map { NoteLite(k: $0.k, v: $0.v, g: $0.g) } }

  // 玩家說了一句（解釋或糾正）
  func coachSay(_ raw: String) async {
    let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(content.lang == .zh ? 200 : 600))
    guard !text.isEmpty, !busy, run != nil else { return }
    if let k = fixing { await doFix(k, text); return }
    guard run!.phase == "scene" else { return }
    busy = true; hooks.stopSpeaking()
    let ep = epoch
    let s = sid, key = curKey, closing = run!.turn >= content.game.turns
    addMsg(ChatMsg(who: "coach", text: text))
    run!.hist.append(HistLine(who: "coach", text: text))
    thinking = true
    let d = await brain.turn(LLMReq(kind: "turn", who: who, lang: content.lang.rawValue, sid: s, key: key, turn: run!.turn, closing: closing, day: run!.day,
                                    history: Array(run!.hist.dropLast()), coach: text, notebook: nbLite))
    guard alive(ep) else { return }
    thinking = false
    run!.turns += 1
    run!.hist.append(HistLine(who: "traveler", text: d.line))
    let e = writeNote(key, d.note, sid: s, fix: false)
    let sayT = Task { await say(d.line, mood: d.mood) }
    await wait(500)
    guard alive(ep) else { return }
    addMsg(ChatMsg(who: "note", nid: e.nid, k: e.k, v: e.v))
    judge(e)
    if !d.bystander.isEmpty { await wait(700); guard alive(ep) else { return }; addMsg(ChatMsg(who: "by", text: d.bystander, name: stext.bystander)) }
    applyFx(content.game.behaviorFx[d.behavior] ?? [:], why: T.name + " " + (content.pack.behaviors[d.behavior] ?? ""))
    await sayT.value
    guard alive(ep) else { return }
    if !closing {
      run!.turn += 1
      let ask2 = content.lines(who, s)[1]
      run!.hist.append(HistLine(who: "traveler", text: ask2))
      busy = false; persist()
      await wait(400); await say(ask2)
    } else {
      run!.phase = "sceneEnd"
      let more = run!.si + 1 < run!.plan[run!.day - 1].count
      addMsg(ChatMsg(who: "sys", text: String(format: L("「%@」結束。"), stext.title) + (more ? L("按「下一個情境」繼續。") : String(format: L("按「天黑了」，看看%@晚上會做什麼。"), T.name))))
      busy = false
    }
    persist()
  }
  @discardableResult func writeNote(_ k: String, _ v: String, sid: String, fix: Bool) -> Note {
    let nid = "\(k)-\(UUID().uuidString.prefix(8))"
    if let i = run!.notebook.firstIndex(where: { $0.k == k }) {
      run!.notebook[i].v = v; run!.notebook[i].g = ""; run!.notebook[i].c = ""; run!.notebook[i].nid = nid
      if fix { run!.notebook[i].fixes += 1 }
      return run!.notebook[i]
    }
    let e = Note(k: k, v: v, g: "", c: "", nid: nid, sid: sid, day: run!.day, fixes: 0)
    run!.notebook.append(e)
    return e
  }
  // 批改（另一個 LLM 角色）：非同步，印章晚一點蓋上
  func judge(_ e: Note) {
    let nid = e.nid
    let t = Task { [weak self] in
      guard let self else { return }
      let r = await brain.judge(LLMReq(kind: "judge", who: who, lang: content.lang.rawValue, key: e.k, note: e.v))
      guard let i = run?.notebook.firstIndex(where: { $0.k == e.k }), run!.notebook[i].nid == nid else { return }
      run!.notebook[i].g = r.grade; run!.notebook[i].c = r.comment
      hooks.sfx("stamp")
      applyFx(content.game.gradeFx[r.grade] ?? [:], why: String(format: L("筆記%@"), content.pack.grades[r.grade] ?? ""))
      persist()
    }
    pending.append(t)
  }
  func waitJudges() async { let p = pending; pending = []; for t in p { await t.value } }
  var judging: Bool { run?.notebook.contains { $0.g.isEmpty } ?? false }

  // 問路人：旁邊的現代人小聲告訴你答案（穿越者聽不到）。每個概念一次，路人好感 −2
  func askBystander() {
    guard run?.phase == "scene", !busy else { return }
    let key = curKey, c = curConcept, v = ["key": c.name, "short": c.short, "he": T.he]
    if run!.asked[key] == true { addMsg(ChatMsg(who: "by", text: fill(content.pack.askAgain, v), name: stext.bystander), save: false); return }
    run!.asked[key] = true
    hooks.sfx("blip")
    addMsg(ChatMsg(who: "by", text: fill(content.pack.askBystander, v), name: stext.bystander))
    applyFx(["favor": -2], why: L("問路人"))
    persist()
  }
  // 點穿越者頭像：自言自語一句
  func quip() {
    guard run != nil, !busy else { return }
    let q = T.quips; guard !q.isEmpty else { return }
    let line = q[quipI % q.count]; quipI += 1
    sayText = line; mood = ["delighted", "amazed", "suspicious", "tipsy"][quipI % 4]
    Task { await hooks.speak(line, who) }
  }
  func next() async {
    guard let r = run, r.phase == "sceneEnd" else { return }
    if r.si + 1 < r.plan[r.day - 1].count { run!.si += 1; await startScene() }
    else { let ep = epoch; await waitJudges(); if alive(ep) { openBedtime() } }
  }

  // ── 糾正筆記（花 1 點）──
  func startFix(_ k: String) {
    guard let r = run, r.ap >= 1, !busy else { return }
    fixing = k; showBook = false
    addMsg(ChatMsg(who: "sys", text: String(format: L("你決定重新解釋「%@」。"), content.cname(k))))
  }
  func cancelFix() { fixing = nil }
  func doFix(_ k: String, _ text: String) async {
    guard let e = note(k), let f = content.concept(k), let r0 = run, r0.ap >= 1 else { fixing = nil; return }
    busy = true; hooks.stopSpeaking()
    let ep = epoch
    addMsg(ChatMsg(who: "coach", text: text))
    thinking = true
    let d = await brain.turn(LLMReq(kind: "fix", who: who, lang: content.lang.rawValue, key: k, day: run!.day, coach: text, notebook: nbLite, old: e.v))
    guard alive(ep) else { return }
    thinking = false
    run!.ap -= 1; run!.fixes += 1
    let n = writeNote(k, d.note, sid: f.s.id, fix: true)
    let sayT = Task { await say(d.line, mood: d.mood) }
    await wait(500)
    guard alive(ep) else { return }
    addMsg(ChatMsg(who: "note", nid: n.nid, k: k, v: n.v, fix: true))
    judge(n)
    applyFx(content.game.behaviorFx[d.behavior] ?? [:], why: T.name + " " + (content.pack.behaviors[d.behavior] ?? ""))
    await sayT.value
    guard alive(ep) else { return }
    fixing = nil; busy = false; persist()
    if run?.phase == "bedtime" { await waitJudges() }
  }

  // ── 睡前、夜晚 ──
  func openBedtime() { guard run != nil else { return }; run!.phase = "bedtime"; persist() }
  var bedNotes: [Note] { guard let r = run else { return [] }; return r.notebook.filter { $0.day == r.day || $0.g != "right" } }

  func goNight() async {
    guard run != nil, !nightThinking else { return }   // 連按「睡覺」只跑一次
    if let done = run!.nights.first(where: { $0.day == run!.day }) { run!.phase = "night"; nightView = done; return }
    run!.phase = "night"; persist()
    nightView = nil; nightThinking = true; hooks.sfx("page")
    let ep = epoch
    await waitJudges()
    guard alive(ep) else { return }
    let e = pickNight(run!.notebook, used: run!.usedNight, day: run!.day, r: Double.random(in: 0..<1))
    var n: Night
    if let e {
      let d = await brain.night(LLMReq(kind: "night", who: who, lang: content.lang.rawValue, key: e.k, day: run!.day, notebook: nbLite, note: e.v, grade: e.g))
      guard alive(ep) else { return }
      n = Night(day: run!.day, key: e.k, note: e.v, grade: e.g, headline: d.headline, story: d.story, line: d.line, fx: [])
      run!.usedNight.append(e.k)
    } else {
      let v = content.vars(who), nn = content.pack.nightNone
      n = Night(day: run!.day, key: "", note: "", grade: "right", headline: fill(nn.headline, v), story: fill(nn.story, v), line: nn.line, fx: [])
    }
    await wait(900)
    guard alive(ep) else { return }
    n.fx = applyFx(content.game.nightFx[n.grade] ?? [:], cap: false, why: L("夜晚事件"))
    run!.nights.append(n)
    nightThinking = false; nightView = n
    hooks.sfx("gong")
    addMsg(ChatMsg(who: "sys", text: L("【深夜快訊】") + n.headline))
    persist(); hooks.saved()
  }
  func dawn() async {
    guard run?.phase == "night", !nightThinking else { return }   // 連按「迎接第 N 天」只跳一天
    nightView = nil
    if run!.day < content.game.days {
      run!.day += 1; run!.si = 0; run!.turn = 0; run!.ap = content.game.apPerDay; run!.phase = "morning"; persist()
      if let l = run!.nights.last?.line, !l.isEmpty { Task { await hooks.speak(l, who) } }
      return
    }
    await showEnding()
  }

  // ── 結局 ──
  func showEnding() async {
    guard run != nil, !endingThinking, run?.phase != "done" else { return }
    let ep = epoch
    run!.phase = "ending"; persist()
    endingThinking = true; endingView = nil; hooks.sfx("page")
    let st = content.allStats(run!), end = endingOf(st), stars = starsOf(st)
    let d = await brain.report(LLMReq(kind: "report", who: who, lang: content.lang.rawValue, history: Array(run!.script.suffix(30)), notebook: nbLite, ending: end, stats: st))
    guard alive(ep) else { return }
    let f = DateFormatter(); f.dateFormat = "yyyy/M/d"
    let rep = Report(type: end, who: who, lang: content.lang.rawValue, headline: d.headline, subhead: d.subhead, story: d.story, poem: d.poem,
                     traveler_review: d.traveler_review, landlady_review: d.landlady_review, best_line: d.best_line,
                     stats: st, stars: stars, no: totals.runs + 1, date: f.string(from: Date()), notes: run!.notebook.count,
                     right: run!.notebook.filter { $0.g == "right" }.count, fixes: run!.fixes)
    run!.ending = rep; run!.phase = "done"
    totals.runs += 1; totals.endings[end, default: 0] += 1
    totals.reports = Array(([rep] + totals.reports).prefix(20))
    endingThinking = false; endingView = rep
    persist(); hooks.saved(); hooks.sfx("chime")
    Task { await hooks.speak(d.poem.joined(separator: content.lang == .zh ? "，" : ", "), who) }
  }

  // ── 測試：自動玩完一整局（good＝每句都講到重點、bad＝每句都含糊）──
  func autoplay(_ style: String, who id: String, seed: UInt64 = 7) async -> String {
    pickSeeded(id, seed: seed)
    var guardN = 0
    while let r = run, r.phase != "done", guardN < 120 {
      guardN += 1
      switch r.phase {
      case "morning": await startScene()
      case "scene":
        let c = curConcept
        await coachSay(style == "good" ? c.name + " " + c.kw.prefix(3).joined(separator: " ") : "……")
      case "sceneEnd": await next()
      case "bedtime":
        if style == "good", let e = run!.notebook.first(where: { $0.g == "wrong" }), run!.ap > 0, let f = content.concept(e.k) {
          startFix(e.k); await coachSay(f.c.kw.prefix(3).joined(separator: " ")); await waitJudges()
        } else { await goNight() }
      case "night": await dawn()
      case "ending": await showEnding()
      default: return "bad phase \(r.phase)"
      }
      await waitJudges()
    }
    return run?.ending?.type ?? "unfinished"
  }
}
