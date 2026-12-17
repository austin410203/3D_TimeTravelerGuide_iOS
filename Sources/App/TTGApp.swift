import SwiftUI

// 穿越者生活導師（原生 iOS，SwiftUI）。網頁版 Gaming/TimeTravelerGuide 是內容正本；這裡用同樣的規則和資料（Sources/Core）。
// 啟動參數（雲端模擬器截圖用）：
//   -screen title|pick|morning|scene|book|bedtime|night|ending|reports|settings   直接開到某個畫面（離線劇本自動玩到那裡）
//   --lang zh|en|ja|ko|es   強制語言       -duo flat|table|book（-fold＝table）  模擬 iPhone Duo 摺痕
//   -offline   不連伺服器                -who caocao   指定穿越者
@main
struct TTGApp: App {
  @State private var model = AppModel()
  var body: some Scene {
    WindowGroup {
      RootView().environment(model)
        .preferredColorScheme(.light)
        .task { await model.boot() }
    }
  }
}

enum Args {
  static let a = ProcessInfo.processInfo.arguments
  static func value(_ k: String) -> String? { if let i = a.firstIndex(of: k), i + 1 < a.count { return a[i + 1] }; return nil }
  static var screen: String? { value("-screen") }
  static var offline: Bool { a.contains("-offline") || screen != nil }
  static var duo: String? { value("-duo") ?? (a.contains("-fold") ? "table" : nil) }
  static var member: Bool { a.contains("-member") }    // 截圖／測試：當作已經是會員
}

@MainActor @Observable final class AppModel {
  var lang: Lang
  var game: Game
  let voice = Voice()
  let net = Net()
  var screen = "title"          // title | pick | game
  var showSettings = false
  var showHelp = false
  var showReports = false
  var showMember = false
  var liveState = "checking"    // checking | live | offline | locked
  var toast: String? = nil
  var settings = Settings.load()

  static func resDir() -> URL { Bundle.main.resourceURL! }
  static func saveDir() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent(Args.screen != nil ? "ttg-shots" : "ttg-saves")
  }

  init() {
    let s = Settings.load()
    let l = Args.value("--lang").flatMap(Lang.init(rawValue:)) ?? s.lang.flatMap(Lang.init(rawValue:)) ?? Lang.fromPreferred(Locale.preferredLanguages)
    lang = l
    UI.lang = l
    UI.load(Self.resDir().appendingPathComponent("ui.json"))
    if Args.screen != nil { try? FileManager.default.removeItem(at: Self.saveDir()) }
    let c = try! Content.load(dir: Self.resDir(), lang: l)
    game = Game(content: c, saves: SaveStore(dir: Self.saveDir()))
    voice.content = c
    wire()
  }
  private func wire() {
    let v = voice
    game.hooks.speak = { [weak self] text, who in guard let self, self.settings.voice else { return }; await v.speak(text, who: who, lang: self.lang) }
    game.hooks.stopSpeaking = { v.stop() }
    game.hooks.sfx = { [weak self] s in guard let self else { return }; if self.settings.sfx { v.sfx(s) }; Haptics.play(s) }
    game.hooks.saved = { [weak self] in guard let self else { return }; self.flash(L("已自動存檔")) }
    game.brain.pid = game.saves.pid
  }
  func flash(_ t: String) { toast = t; Task { try? await Task.sleep(nanoseconds: 2_200_000_000); if toast == t { toast = nil } } }

  func boot() async {
    _ = Member.shared
    if Args.offline { liveState = "offline" } else {
      let h = await net.health()
      liveState = h.state
      voice.apiTts = h.tts
      if h.state == "live" { let n = net; game.brain.live = { q in await n.llm(q) } }
    }
    voice.net = liveState == "live" ? net : nil
    if let s = Args.screen { await ShotDriver.drive(self, to: s) }
  }

  func setLang(_ l: Lang?) {
    settings.lang = l?.rawValue; settings.save()
    let nl = l ?? Lang.fromPreferred(Locale.preferredLanguages)
    guard nl != lang, let c = try? Content.load(dir: Self.resDir(), lang: nl) else { return }
    voice.stop()
    lang = nl; UI.lang = nl; voice.content = c
    game.reload(content: c)
  }
  func useSlot(_ n: Int) { voice.stop(); game.saves.use(n); game.reload(); screen = "title" }

  // 開始／繼續
  func startOrContinue() {
    if game.inProgress { screen = "game"; Task { await game.resume() } } else { screen = "pick" }
  }
  func pick(_ id: String) { game.pick(id); screen = "game" }
}

struct Settings: Codable {
  var voice = true, sfx = true
  var lang: String? = nil
  static func load() -> Settings {
    guard let d = UserDefaults.standard.data(forKey: "ttg.settings"), let s = try? JSONDecoder().decode(Settings.self, from: d) else { return Settings() }
    return s
  }
  func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "ttg.settings") } }
}

// 截圖用：離線劇本把遊戲推進到指定畫面
enum ShotDriver {
  @MainActor static func drive(_ m: AppModel, to s: String) async {
    let g = m.game
    g.fast = true; g.brain.fast = true
    m.settings.voice = false
    let who = Args.value("-who") ?? "libai"
    func play(until stop: (Run) -> Bool) async {
      var n = 0
      while let r = g.run, !stop(r), r.phase != "done", n < 80 {
        n += 1
        switch r.phase {
        case "morning": await g.startScene()
        case "scene": let c = g.curConcept; await g.coachSay(n % 3 == 0 ? "……" : c.name + " " + c.kw.prefix(2).joined(separator: " "))
        case "sceneEnd": await g.next()
        case "bedtime": await g.goNight()
        case "night": await g.dawn()
        case "ending": await g.showEnding()
        default: break
        }
        await g.waitJudges()
      }
    }
    switch s {
    case "title": m.screen = "title"
    case "pick": m.screen = "pick"
    case "settings": m.screen = "title"; m.showSettings = true
    case "member": m.screen = "title"; m.showMember = true
    default:
      g.pickSeeded(who, seed: 11); m.screen = "game"
      switch s {
      case "morning": break
      case "scene": await g.startScene(); let c = g.curConcept; await g.coachSay(c.name + " " + c.kw.prefix(2).joined(separator: " ")); g.askBystander()
      case "book": await play { $0.day == 2 && $0.phase == "morning" }; g.showBook = true
      case "bedtime": await play { $0.phase == "bedtime" }
      case "night": await play { $0.phase == "bedtime" }; await g.goNight()
      case "ending", "reports":
        await play { _ in false }
        if s == "reports" { m.screen = "title"; m.showReports = true }
      default: break
      }
    }
    g.fast = false; g.brain.fast = false
  }
}
