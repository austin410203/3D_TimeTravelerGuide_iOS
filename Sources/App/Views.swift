import SwiftUI
import Combine

struct RootView: View {
  @Environment(AppModel.self) var m
  @State private var duo = DuoMode.none
  var body: some View {
    ZStack {
      Theme.paper.ignoresSafeArea()
      switch m.screen {
      case "game": GameView(duo: duo)
      case "pick": PickView()
      default: TitleView(duo: duo)
      }
      if let t = m.toast { VStack { Spacer(); Text(t).font(.callout.bold()).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10).background(Capsule().fill(Theme.ink.opacity(0.85))).padding(.bottom, 120) }.transition(.opacity).allowsHitTesting(false) }
    }
    .background(DuoReader(mode: $duo).ignoresSafeArea())
    .sheet(isPresented: Binding(get: { m.showSettings }, set: { m.showSettings = $0 })) { SettingsView() }
    .sheet(isPresented: Binding(get: { m.showHelp }, set: { m.showHelp = $0 })) { HelpView() }
    .sheet(isPresented: Binding(get: { m.showReports }, set: { m.showReports = $0 })) { ReportsView() }
    .sheet(isPresented: Binding(get: { m.showMember }, set: { m.showMember = $0 })) { MemberSheet() }
    .tint(Theme.red)
  }
}

// ── 標題 ──
struct TitleView: View {
  @Environment(AppModel.self) var m
  var duo: DuoMode
  @State private var i = 0
  @State private var sure = false
  let timer = Timer.publish(every: 2.6, on: .main, in: .common).autoconnect()
  var body: some View {
    let ids = m.game.content.ids, id = ids[i % ids.count]
    GeometryReader { geo in
      let split: Bool = { if case .table = duo { return true }; if case .book = duo { return true }; return false }()
      let content = VStack(spacing: 14) {
        Text(L("穿越者生活導師")).font(Theme.serif(geo.size.width > 600 ? 46 : 36, .heavy)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
        Text(L("歷史人物穿越到現代台北，你是他們的生活導師。用自己的話解釋手機、捷運、外送……他們會照自己的理解寫進筆記本，晚上自己出門。"))
          .font(.callout).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).padding(.horizontal, 8)
        ZStack(alignment: .bottomTrailing) {
          Art.portrait(id, "delighted").resizable().scaledToFit().frame(maxHeight: split ? 220 : min(340, geo.size.height * 0.36)).id(id).transition(.opacity)
          Seal(text: m.game.content.text(id).name, size: 18).padding(8)
        }
        HStack(spacing: 6) { ForEach(ids, id: \.self) { x in Art.face(x, "delighted").resizable().scaledToFit().frame(width: 38, height: 38).clipShape(Circle()).overlay(Circle().stroke(x == id ? Theme.red : Theme.line, lineWidth: 2)) } }
      }
      let buttons = VStack(spacing: 10) {
        Button(action: { m.startOrContinue() }) {
          Text(m.game.inProgress ? String(format: L("繼續：帶%@的第 %d 天"), m.game.content.text(m.game.who).name, m.game.run?.day ?? 1) : L("選一位穿越者"))
        }.buttonStyle(InkButton())
        if m.game.inProgress {
          Button(sure ? L("再按一次：目前的進度會不見") : L("從第 1 天重新開始")) { if sure { sure = false; m.screen = "pick" } else { sure = true } }.buttonStyle(InkButton(kind: "soft"))
        }
        HStack(spacing: 10) {
          Button(L("評估書")) { m.showReports = true }.buttonStyle(InkButton(kind: "soft"))
          Button(L("玩法")) { m.showHelp = true }.buttonStyle(InkButton(kind: "soft"))
          Button(L("設定")) { m.showSettings = true }.buttonStyle(InkButton(kind: "soft"))
        }
        if !Member.shared.active {
          Button { m.showMember = true } label: { Label(L("穿越者會員：七位全開、沒有廣告"), systemImage: "crown.fill") }.buttonStyle(InkButton(kind: "teal")).accessibilityIdentifier("member")
        }
        Text(modeLine).font(.footnote).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
      }
      Group {
        switch duo {
        case .table(let f):
          VStack(spacing: 0) { content.frame(height: max(240, f.minY - geo.frame(in: .global).minY)); Spacer().frame(height: f.height); buttons.padding(.horizontal, 24).frame(maxHeight: .infinity) }
        case .book(let f):
          HStack(spacing: 0) { content.frame(width: max(260, f.minX - geo.frame(in: .global).minX)).padding(.horizontal, 16); Spacer().frame(width: f.width); buttons.padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity) }
        default:
          VStack(spacing: 0) {
            ScrollView { VStack(spacing: 22) { content; buttons }.padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 30).frame(maxWidth: 560).frame(maxWidth: .infinity) }
            AdBanner().padding(.horizontal, 8)
          }
        }
      }
    }
    .onReceive(timer) { _ in withAnimation(.easeInOut(duration: 0.5)) { i += 1 } }
  }
  var modeLine: String {
    switch m.liveState {
    case "live": return L("連線模式：穿越者會即時回應你說的每一句話。")
    case "checking": return L("連線中……")
    default: return L("離線劇本模式：穿越者只聽得懂關鍵字（連上伺服器後會即時回應）。")
    }
  }
}

// ── 選穿越者 ──
struct PickView: View {
  @Environment(AppModel.self) var m
  @State private var locked: String? = nil
  var body: some View {
    let c = m.game.content
    let done = m.game.totals.reports.reduce(into: [String: Int]()) { $0[$1.who, default: 0] += 1 }
    VStack(spacing: 0) {
      HStack { Text(L("選一位穿越者")).font(Theme.serif(26, .heavy)); Spacer(); Button { m.screen = "title" } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Theme.ink2) } }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
          ForEach(c.ids, id: \.self) { id in
            let t = c.text(id)
            let open = Member.shared.unlocked(id)
            Button { if open { m.pick(id) } else { locked = id } } label: {
              HStack(alignment: .top, spacing: 12) {
                Art.portrait(id, "idle").resizable().scaledToFit().frame(width: 96, height: 120)
                VStack(alignment: .leading, spacing: 4) {
                  HStack {
                    Text(t.name).font(Theme.serif(21, .heavy)); Text(t.title).font(.caption.bold()).foregroundStyle(Theme.red)
                    if !open { Spacer(minLength: 0); Label(L("會員"), systemImage: "lock.fill").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Theme.gold)) }
                  }
                  Text("\(t.group)・\(t.era)").font(.caption).foregroundStyle(Theme.teal)
                  Text(t.blurb).font(.footnote).foregroundStyle(Theme.ink2).lineLimit(5).multilineTextAlignment(.leading)
                  if let n = done[id] { Text(String(format: L("已帶過 %d 次"), n)).font(.caption2.bold()).foregroundStyle(Theme.gold) }
                }
                Spacer(minLength: 0)
              }.foregroundStyle(Theme.ink).padding(12).background(RoundedRectangle(cornerRadius: 16).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
            }.buttonStyle(.plain).accessibilityIdentifier("pick-\(id)")
          }
        }.padding(.horizontal, 16)
        Button(L("隨便選一位")) { m.pick(c.ids.filter { Member.shared.unlocked($0) }.randomElement() ?? "libai") }.buttonStyle(InkButton(kind: "soft")).padding(16)
      }
      AdBanner().padding(.horizontal, 8)
    }
    .confirmationDialog(locked.map { String(format: L("%@是會員穿越者"), c.text($0).name) } ?? "", isPresented: Binding(get: { locked != nil }, set: { if !$0 { locked = nil } }), titleVisibility: .visible) {
      if let id = locked {
        Button(L("成為會員：七位全開、沒有廣告")) { locked = nil; m.showMember = true }
        if Ads.shared.trialsLeft > 0 && Ads.shared.rewardReady {
          Button(String(format: L("看一則廣告，試帶一局（今天還剩 %d 次）"), Ads.shared.trialsLeft)) {
            locked = nil
            Task { if await Ads.shared.watchForTrial(stop: { m.voice.stop() }) { m.pick(id) } else { m.flash(L("廣告沒有看完，這次不算")) } }
          }
        }
        Button(L("取消"), role: .cancel) { locked = nil }
      }
    } message: {
      Text(Ads.shared.trialsLeft > 0 ? L("免費版可以帶李白、拿破崙、居禮夫人。") : L("今天的試帶次數用完了，明天再來，或成為會員。"))
    }
  }
}
