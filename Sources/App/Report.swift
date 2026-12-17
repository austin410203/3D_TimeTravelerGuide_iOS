import SwiftUI
import UniformTypeIdentifiers

// 穿越者生活評估書（同網頁版 report.js）：本局金句（玩家原話）、穿越者評你、房東阿姨評穿越者、筆記數據、結局印章。
// 分享：文字＋1080×1350 圖片（ImageRenderer 把同一張卡片畫成圖）。
struct ReportCardView: View {
  @Environment(AppModel.self) var m
  var r: Report
  var forImage = false
  var body: some View {
    let c = m.game.content, t = c.text(r.who)
    VStack(alignment: .leading, spacing: 12) {
      HStack { Text(L("穿越者生活評估書") + String(format: " No.%03d", r.no)).font(Theme.serif(15, .heavy)); Spacer(); Text(r.date).font(.caption).foregroundStyle(Theme.ink2) }
      if forImage { Text(r.headline).font(Theme.serif(24, .heavy)).fixedSize(horizontal: false, vertical: true) }
      HStack { Spacer(); Seal(text: c.pack.endings[r.type]?.name ?? r.type, size: 16) }
      Group {
        if !r.best_line.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            Text("「\(r.best_line)」").font(Theme.serif(19, .bold)).fixedSize(horizontal: false, vertical: true)
            Text(L("— 生活導師本局金句")).font(.caption).foregroundStyle(Theme.ink2)
          }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.7)))
        } else { Text(L("（本局沒有金句）")).font(.caption).foregroundStyle(Theme.ink2) }
      }
      review(face: Art.face(r.who, r.stars.traveler >= 3 ? "delighted" : r.stars.traveler >= 2 ? "idle" : "suspicious"), who: fill(c.pack.reviewerTraveler, ["name": t.name]), stars: r.stars.traveler, text: r.traveler_review)
      review(face: nil, who: c.pack.reviewerLandlady, stars: r.stars.landlady, text: r.landlady_review)
      if forImage { Text(r.poem.joined(separator: "　")).font(Theme.serif(18, .bold)).foregroundStyle(Theme.red) }
      Text(String(format: L("筆記 %d 條、正解 %d 條、糾正 %d 次"), r.notes, r.right, r.fixes)).font(.caption).foregroundStyle(Theme.ink2)
      if forImage { Text(L("穿越者生活導師") + "・Empty Office").font(.caption2.bold()).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .trailing) }
    }
    .padding(16).background(RoundedRectangle(cornerRadius: 18).fill(Theme.paper2.opacity(0.7))).overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.red.opacity(0.5), lineWidth: 1.5))
  }
  func review(face: Image?, who: String, stars: Int, text: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
      if let face { face.resizable().frame(width: 44, height: 44).clipShape(Circle()) }
      else { Text(L("房東")).font(.caption.bold()).foregroundStyle(.white).frame(width: 44, height: 44).background(Circle().fill(Theme.teal)) }
      VStack(alignment: .leading, spacing: 2) {
        Text(who).font(.caption.bold())
        Text(String(repeating: "★", count: stars) + String(repeating: "☆", count: 5 - stars)).font(.callout).foregroundStyle(Theme.gold)
        Text("「\(text.isEmpty ? "……" : text)」").font(.callout).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

@MainActor func reportText(_ r: Report, _ c: Content) -> String {
  let t = c.text(r.who), st = { (n: Int) in String(repeating: "★", count: n) + String(repeating: "☆", count: 5 - n) }
  return [L("【穿越者生活評估書】") + r.headline, r.subhead, r.story, t.farewellLabel + c.sep + r.poem.joined(separator: c.lang == .zh ? "，" : " / "),
          fill(c.pack.reviewerTraveler, ["name": t.name]) + c.sep + "「\(r.traveler_review)」" + st(r.stars.traveler),
          c.pack.reviewerLandlady + c.sep + "「\(r.landlady_review)」" + st(r.stars.landlady),
          r.best_line.isEmpty ? "" : L("本局金句") + c.sep + "「\(r.best_line)」",
          "— " + L("穿越者生活導師")].filter { !$0.isEmpty }.joined(separator: "\n")
}
@MainActor func reportImage(_ r: Report, model: AppModel) -> UIImage? {
  let v = ReportCardView(r: r, forImage: true).environment(model).frame(width: 360).padding(18).background(Theme.paper)
  let ren = ImageRenderer(content: v); ren.scale = 3
  return ren.uiImage
}
struct ShareButtons: View {
  @Environment(AppModel.self) var m
  var r: Report
  @State private var img: UIImage? = nil
  var body: some View {
    HStack(spacing: 10) {
      ShareLink(item: reportText(r, m.game.content)) { Label(L("分享評估書"), systemImage: "square.and.arrow.up") }.buttonStyle(InkButton())
      if let img {
        ShareLink(item: Image(uiImage: img), preview: SharePreview(L("穿越者生活評估書"), image: Image(uiImage: img))) { Label(L("分享圖片"), systemImage: "photo") }.buttonStyle(InkButton(kind: "soft"))
      }
    }.onAppear { img = reportImage(r, model: m) }
  }
}

struct ReportsView: View {
  @Environment(AppModel.self) var m
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      ScrollView {
        LazyVStack(spacing: 14) {
          if m.game.totals.reports.isEmpty { Text(L("還沒有評估書。帶一位穿越者過完三天就會有一份。")).foregroundStyle(Theme.ink2).padding(40) }
          ForEach(m.game.totals.reports) { r in
            VStack(alignment: .leading, spacing: 8) {
              Text(String(format: "No.%03d・", r.no) + m.game.content.text(r.who).name + "　" + r.headline).font(.headline)
              ReportCardView(r: r)
              ShareButtons(r: r)
            }
          }
        }.padding(16)
      }.background(Theme.paper).navigationTitle(L("評估書")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(L("關閉")) { dismiss() } }
    }
  }
}

struct HelpView: View {
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(Array(helpRows.enumerated()), id: \.offset) { _, h in Card { VStack(alignment: .leading, spacing: 6) { Text(h.0).font(.headline); Text(h.1).font(.callout).foregroundStyle(Theme.ink2) } } }
        }.padding(16)
      }.background(Theme.paper).navigationTitle(L("玩法")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(L("關閉")) { dismiss() } }
    }
  }
  var helpRows: [(String, String)] { [
    (L("你是生活導師"), L("一位歷史人物穿越到現代台北。三天內，用你自己的話解釋他遇到的現代事物。")),
    (L("他只聽得懂你說的"), L("講清楚「用來做什麼」他就懂；含糊、開玩笑或講錯，他會用自己時代的邏輯自信地誤會。")),
    (L("認知筆記本"), L("他把理解寫進筆記本，旁邊的現代人會蓋章批改：正解、半懂、誤解。")),
    (L("晚上他自己出門"), L("每晚他照筆記行動。寫錯的最容易被拿來用，隔天就上新聞。睡前可以花點數重新解釋。")),
    (L("問路人"), L("不知道怎麼講？問旁邊的現代人，他會小聲告訴你答案（路人好感 −2）。你還是要用自己的話講。")),
    (L("結局"), L("三天後依適應度、爆紅度、路人好感、報警機率決定結局，還有一份可以分享的生活評估書。")),
  ] }
}

struct SettingsView: View {
  @Environment(AppModel.self) var m
  @Environment(\.dismiss) var dismiss
  @State private var exportURL: URL? = nil
  @State private var importing = false
  @State private var msg = ""
  var body: some View {
    NavigationStack {
      Form {
        Section(L("聲音")) {
          Toggle(L("穿越者說話"), isOn: Binding(get: { m.settings.voice }, set: { m.settings.voice = $0; m.settings.save(); if !$0 { m.voice.stop() } }))
          Toggle(L("音效與震動"), isOn: Binding(get: { m.settings.sfx }, set: { m.settings.sfx = $0; m.settings.save() }))
        }
        Section(L("語言")) {
          Picker(L("語言"), selection: Binding(get: { m.settings.lang ?? "auto" }, set: { m.setLang($0 == "auto" ? nil : Lang(rawValue: $0)) })) {
            Text(L("跟著手機")).tag("auto")
            ForEach(Lang.allCases, id: \.self) { Text($0.native).tag($0.rawValue) }
          }
        }
        Section(L("存檔")) {
          ForEach(1...SaveStore.slots, id: \.self) { n in
            let f = m.game.saves.load(n)
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(String(format: L("存檔 %d"), n) + (n == m.game.saves.slot ? L("（使用中）") : "")).font(.headline)
                Text(summary(f)).font(.caption).foregroundStyle(Theme.ink2)
              }
              Spacer()
              if n != m.game.saves.slot { Button(L("切換")) { m.useSlot(n); dismiss() }.buttonStyle(.bordered) }
            }
          }
          Button(L("匯出目前的存檔（.json）")) { exportURL = writeExport() }
          if let exportURL { ShareLink(item: exportURL) { Label(L("分享存檔檔案"), systemImage: "square.and.arrow.up") } }
          Button(L("匯入存檔到目前的欄位")) { importing = true }
          if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(Theme.teal) }
        }
        Section(L("穿越者會員")) {
          if Member.shared.active {
            Label(L("你已經是會員，謝謝支持。"), systemImage: "crown.fill").foregroundStyle(Theme.teal)
            Button(L("管理訂閱")) { Task { await Member.shared.manage() } }
          } else {
            Button(L("成為會員：七位全開、沒有廣告")) { dismiss(); m.showMember = true }
          }
          Button(L("恢復購買")) { Task { let ok = await Member.shared.restore(); msg = ok ? L("已恢復會員") : L("沒有找到會員訂閱") } }
          if Ads.shared.hasPrivacyOptions { Button(L("廣告隱私選項")) { Ads.shared.showPrivacyOptions() } }
        }
        Section(L("連線")) {
          Text(serverLine).font(.footnote)
          Link(L("隱私權政策"), destination: URL(string: "https://emptyoffice.app/legal/traveler/privacy.html")!)
          Link(L("支援與聯絡"), destination: URL(string: "https://emptyoffice.app/legal/traveler/support.html")!)
          Text("v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")").font(.caption2).foregroundStyle(Theme.ink2)
        }
      }
      .navigationTitle(L("設定")).navigationBarTitleDisplayMode(.inline)
      .toolbar { Button(L("關閉")) { dismiss() } }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { res in
        guard case .success(let url) = res else { return }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if let d = try? Data(contentsOf: url), m.game.saves.importData(d) { m.game.reload(); msg = L("匯入完成") } else { msg = L("這不是穿越者生活導師的存檔") }
      }
    }
  }
  func summary(_ f: SlotFile) -> String {
    var parts: [String] = []
    if let r = f.run, r.phase != "done" { parts.append(String(format: L("進行中：%@第 %d 天・筆記 %d 條"), m.game.content.text(r.who).name, r.day, r.notebook.count)) }
    if f.totals.runs > 0 { parts.append(String(format: L("完成 %d 局・結局 %d/4"), f.totals.runs, f.totals.endings.count)) }
    return parts.isEmpty ? L("空的") : parts.joined(separator: "\n")
  }
  var serverLine: String {
    switch m.liveState {
    case "live": return L("即時模式：穿越者由 AI 即時回應（需要網路）。")
    case "locked": return L("伺服器還沒開放 App 連線，目前用離線劇本。")
    default: return L("離線劇本模式（沒有連到伺服器）。")
    }
  }
  func writeExport() -> URL? {
    guard let d = m.game.saves.exportData() else { return nil }
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("TimeTravelerGuide_slot\(m.game.saves.slot).json")
    try? d.write(to: u); return u
  }
}
