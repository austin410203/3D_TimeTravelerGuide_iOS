import SwiftUI

// 遊戲畫面：舞台（約 6 成螢幕：穿越者大頭像、最新台詞、最新筆記卡、路人一句）＋兩行對話紀錄＋輸入框＋正中間的大麥克風。
// 早上行程、睡前、夜晚新聞、結局是蓋在上面的卡片（Overlays.swift）。
struct GameView: View {
  @Environment(AppModel.self) var m
  var duo: DuoMode
  @State private var input = ""
  @State private var mic = Mic()
  @State private var micHint = ""
  @State private var deskTab = 0
  @FocusState private var focused: Bool

  var body: some View {
    let g = m.game
    GeometryReader { geo in
      let g0 = geo.frame(in: .global)
      ZStack {
        switch duo {
        case .table(let f):
          VStack(spacing: 0) {
            VStack(spacing: 6) { TopBar(); StageView(compact: true) }.padding(.horizontal, 12).frame(height: max(220, f.minY - g0.minY)).clipped()
            Spacer().frame(height: f.height)
            VStack(spacing: 8) { DeskPane(tab: $deskTab); inputArea }.padding(.horizontal, 14).frame(maxHeight: .infinity)
          }
        case .book(let f):
          HStack(spacing: 0) {
            VStack(spacing: 8) { TopBar(); StageView(compact: false); inputArea }.padding(.horizontal, 12).frame(width: max(260, f.minX - g0.minX))
            Spacer().frame(width: f.width)
            DeskPane(tab: $deskTab).padding(.horizontal, 14).frame(maxWidth: .infinity)
          }
        default:
          VStack(spacing: 8) {
            TopBar()
            // 打字時（鍵盤升起）：舞台精簡、收起對話紀錄，對白可捲動，不會疊到別的字（老闆 2026-12-17）
            StageView(compact: focused || geo.size.height < 700, typing: focused).frame(maxHeight: .infinity)
            if !focused { LogStrip() }
            inputArea
          }.padding(.horizontal, 12).padding(.bottom, 4)
          if case .flat(let r) = duo { CreaseMark(r: r).ignoresSafeArea() }
        }
        Overlays()
      }
    }
    .sheet(isPresented: Binding(get: { g.showBook }, set: { g.showBook = $0 })) { BookView() }
    .sheet(isPresented: Binding(get: { g.showLog }, set: { g.showLog = $0 })) { LogView().presentationDetents([.medium, .large]) }
    .onAppear { mic.onFinish = { s in voiceResult(s) } }
  }

  // 輸入框＋送出＋大麥克風（按住說話，放開後字放進輸入框，玩家自己按送出）
  @ViewBuilder var inputArea: some View {
    let g = m.game, canTalk = g.canTalk
    VStack(spacing: 6) {
      if let k = g.fixing {
        HStack { Text(String(format: L("正在糾正「%@」"), g.content.cname(k))).font(.footnote.bold()).foregroundStyle(Theme.red); Spacer(); Button(L("取消")) { g.cancelFix() }.font(.footnote.bold()) }
          .padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 10).fill(Theme.red.opacity(0.08)))
      }
      if let r = g.run, r.phase == "sceneEnd", g.fixing == nil {
        let more = (r.si + 1) < r.plan[max(0, min(r.plan.count, r.day) - 1)].count
        Button { Task { await g.next() } } label: { Label(more ? L("下一個情境") : L("天黑了"), systemImage: more ? "arrow.right" : "moon.stars.fill") }
          .buttonStyle(InkButton()).accessibilityIdentifier("next")
      } else {
        // 老闆 2026-12-17：輸入框放大（3～6 行、17pt），麥克風縮小移到右邊，送出在麥克風下面
        HStack(alignment: .top, spacing: 8) {
          TextField(placeholder, text: $input, axis: .vertical).font(.system(size: 17)).lineLimit(focused ? 2...4 : 3...6).focused($focused)
            .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: focused ? 64 : 104, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Theme.teal : Theme.line, lineWidth: focused ? 1.5 : 1))
            .disabled(!canTalk).submitLabel(.send).onSubmit(send).accessibilityIdentifier("input")
          VStack(spacing: 6) {
            micButton(enabled: canTalk || mic.listening)
            Button(action: send) { Image(systemName: "paperplane.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 46, height: 46)
              .background(Circle().fill(input.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.ink2.opacity(0.35) : Theme.red)) }
              .disabled(!canTalk || input.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("send")
          }.frame(width: 58)
        }
        if !focused || !micHint.isEmpty { Text(micHint.isEmpty ? L("按住麥克風說話，放開後可以先改字再送出。") : micHint).font(.caption).foregroundStyle(Theme.ink2).lineLimit(2).multilineTextAlignment(.center) }
      }
    }
  }
  func micButton(enabled: Bool) -> some View {
    let on = mic.listening
    return ZStack {
      Circle().fill(on ? Theme.red : Theme.teal).frame(width: 52, height: 52).shadow(color: (on ? Theme.red : Theme.teal).opacity(0.35), radius: on ? 10 : 4)
      if on { Circle().stroke(Theme.red.opacity(0.4), lineWidth: 4).frame(width: 60, height: 60) }
      Image(systemName: on ? "waveform" : "mic.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
    }
    .frame(width: 58, height: 58).contentShape(Rectangle())
    .opacity(enabled ? 1 : 0.4).scaleEffect(on ? 1.08 : 1).animation(.spring(duration: 0.2), value: on)
    .gesture(DragGesture(minimumDistance: 0)
      .onChanged { _ in if enabled && !mic.listening { m.voice.stop(); micHint = L("正在聽……說完放開"); Task { await mic.begin(lang: m.lang); if mic.status == "denied" { micHint = L("請到「設定」允許麥克風和語音辨識，或直接打字。") } else if mic.status == "unavailable" { micHint = L("這台裝置現在不能用語音辨識，請打字。") } } } }
      .onEnded { _ in mic.end() })
    .onChange(of: mic.text) { _, t in if mic.listening { input = t } }
    .accessibilityLabel(L("按住說話")).accessibilityIdentifier("mic")
  }
  func voiceResult(_ s: String) {
    if s.isEmpty { micHint = L("沒聽到聲音，再按住說一次，或直接打字。"); return }
    input = s; micHint = L("可以改一改，再按右邊的送出。")
  }
  var placeholder: String {
    let g = m.game
    if let k = g.fixing { return String(format: L("重新跟%@解釋「%@」……"), g.T.name, g.content.cname(k)) }
    if g.run?.phase == "scene" { return String(format: L("跟%@解釋「%@」是什麼……"), g.T.name, g.curConcept.name) }
    return ""
  }
  func send() {
    let t = input; guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    input = ""; micHint = ""; focused = false
    Task { await m.game.coachSay(t) }
  }
}

struct TopBar: View {
  @Environment(AppModel.self) var m
  @State private var menu = false
  var body: some View {
    let g = m.game, r = g.run
    VStack(spacing: 6) {
      HStack(spacing: 10) {
        Menu {
          Button { m.voice.stop(); g.persist(); m.screen = "title" } label: { Label(L("回標題"), systemImage: "house") }
          Button { m.showHelp = true } label: { Label(L("玩法"), systemImage: "questionmark.circle") }
          Button { m.showSettings = true } label: { Label(L("設定與存檔"), systemImage: "gearshape") }
        } label: { Image(systemName: "line.3.horizontal").font(.title3.bold()).foregroundStyle(Theme.ink).frame(width: 38, height: 38).background(Circle().fill(Theme.card)) }
        .accessibilityIdentifier("menu")
        Text(String(format: L("第 %d 天／%d"), r?.day ?? 1, g.content.game.days)).font(Theme.serif(17, .heavy))
        if let r, r.phase == "scene" || r.phase == "sceneEnd" { Text(String(format: L("情境 %d/%d"), r.si + 1, r.plan[r.day - 1].count)).font(.caption.bold()).foregroundStyle(Theme.ink2) }
        Spacer()
        HStack(spacing: 3) { ForEach(0..<g.content.game.apPerDay, id: \.self) { i in Circle().fill(i < (r?.ap ?? 0) ? Theme.red : Theme.line).frame(width: 9, height: 9) } }
          .accessibilityLabel(L("糾正點數"))
        Button { g.showBook = true } label: { HStack(spacing: 4) { Image(systemName: "book.closed.fill"); Text("\(r?.notebook.count ?? 0)").font(.callout.bold()) }
          .foregroundStyle(Theme.ink).padding(.horizontal, 10).padding(.vertical, 7).background(Capsule().fill(Theme.card)) }.accessibilityIdentifier("book")
      }
      Meters()
    }
  }
}
struct Meters: View {
  @Environment(AppModel.self) var m
  var body: some View {
    let st = m.game.stats, names = m.game.content.pack.stats
    HStack(spacing: 8) {
      ForEach(["adapt", "viral", "favor", "police"], id: \.self) { k in
        let v = st[k] ?? 0
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 2) { Text(names[k] ?? k).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0); Text(k == "adapt" || k == "police" ? "\(v)%" : "\(v)").font(.system(size: 10, weight: .heavy)) }
          GeometryReader { gg in ZStack(alignment: .leading) { Capsule().fill(Theme.line.opacity(0.5)); Capsule().fill(k == "police" ? Theme.red : k == "viral" ? Theme.gold : Theme.teal).frame(width: gg.size.width * CGFloat(v) / 100) } }.frame(height: 5)
        }.animation(.easeOut(duration: 0.4), value: v)
      }
    }
  }
}

// 舞台
struct StageView: View {
  @Environment(AppModel.self) var m
  var compact: Bool
  var typing = false
  @State private var openSit = false
  @State private var fxShown = false
  var body: some View {
    let g = m.game, s = g.stext, sc = g.scenario, inScene = g.run?.phase == "scene" || g.run?.phase == "sceneEnd"
    VStack(spacing: 8) {
      if inScene && !typing {
        HStack(alignment: .top, spacing: 10) {
          Image(systemName: sceneSymbol(sc.icon)).font(.title2).foregroundStyle(Theme.teal).frame(width: 40, height: 40).background(Circle().fill(Theme.mint.opacity(0.15)))
          VStack(alignment: .leading, spacing: 2) {
            Text(s.title).font(Theme.serif(18, .heavy))
            Text(String(format: L("%@・旁邊有%@"), s.place, s.bystander)).font(.caption).foregroundStyle(Theme.ink2)
            Text(fill(s.situation, g.content.vars(g.who))).font(.footnote).foregroundStyle(Theme.ink).lineLimit(openSit ? nil : (compact ? 1 : 2)).onTapGesture { openSit.toggle() }
          }
          Spacer(minLength: 0)
        }.padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Theme.card.opacity(0.9)))
      }
      GeometryReader { sg in
      let pw = min(compact ? 150 : 210, sg.size.width * 0.42)
      ZStack(alignment: .bottomTrailing) {
        RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Theme.mint.opacity(0.10), Theme.gold.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing))
        Button { g.quip() } label: { Art.portrait(g.who, g.mood).resizable().scaledToFit() }
          .buttonStyle(.plain).frame(maxWidth: pw).padding(.trailing, 4).accessibilityIdentifier("portrait")
        ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: 8) {
          Bubble(text: g.thinking ? String(format: L("%@在想……"), g.T.name) : g.sayText, faded: g.thinking)
          if let n = g.stageNote { NoteCard(msg: n) }
          if let b = g.byLine { Text("\(b.name)\(g.content.sep)\(b.text)").font(.footnote).foregroundStyle(Theme.ink2).padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.6))) }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.trailing, pw * 0.7).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        if let fx = g.fxFlash, fxShown {
          VStack(alignment: .trailing, spacing: 2) {
            if !fx.why.isEmpty { Text(fx.why).font(.caption2.bold()) }
            HStack(spacing: 6) { ForEach(fx.changes, id: \.k) { c in Text("\(g.content.pack.stats[c.k] ?? c.k) \(c.d > 0 ? "+" : "")\(c.d)").font(.caption.bold()).foregroundStyle((c.k == "favor" ? c.d : -c.d) > 0 ? Theme.teal : Theme.red) } }
          }.padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Theme.card.opacity(0.95))).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(8).transition(.opacity)
        }
      }
      }.clipped()
      if g.run?.phase == "scene" {
        HStack {
          Text(L("正在解釋")).font(.caption).foregroundStyle(Theme.ink2)
          Text(g.curConcept.name).font(Theme.serif(16, .heavy)).foregroundStyle(Theme.red)
          Spacer()
          Button { g.askBystander() } label: { Label(L("問路人"), systemImage: "person.wave.2") }
            .font(.footnote.bold()).padding(.horizontal, 10).padding(.vertical, 6).background(Capsule().fill(Theme.card))
            .opacity(g.run?.asked[g.curKey] == true ? 0.5 : 1).accessibilityIdentifier("ask")
        }
      }
    }
    .onChange(of: g.fxFlash?.n) { _, _ in withAnimation { fxShown = true }; Task { try? await Task.sleep(nanoseconds: 2_600_000_000); withAnimation { fxShown = false } } }
  }
}
struct Bubble: View {
  var text: String; var faded = false
  var body: some View {
    if !text.isEmpty {
      Text(text).font(.system(size: 17, weight: .medium)).foregroundStyle(faded ? Theme.ink2 : Theme.ink).padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
        .fixedSize(horizontal: false, vertical: true).animation(.easeOut(duration: 0.2), value: text)
    }
  }
}
struct NoteCard: View {
  @Environment(AppModel.self) var m
  var msg: ChatMsg
  var body: some View {
    let g = m.game, e = g.note(msg.k), current = e?.nid == msg.nid
    VStack(alignment: .leading, spacing: 4) {
      Text(String(format: msg.fix ? L("%@改寫了筆記") : L("%@在筆記本寫下"), g.T.name) + g.content.sep + g.content.cname(msg.k)).font(.caption2.bold()).foregroundStyle(Theme.ink2)
      Text(msg.v).font(Theme.serif(15, .semibold)).foregroundStyle(Theme.ink)
      StampView(g: current ? (e?.g ?? "") : "", comment: current ? (e?.c ?? "") : "")
    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xFFFDF6))).overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.gold.opacity(0.5)))
  }
}
// 收合的對話紀錄：只露最後兩行，點了打開完整紀錄
struct LogStrip: View {
  @Environment(AppModel.self) var m
  var body: some View {
    let g = m.game, lines = (g.run?.chat ?? []).filter { ["coach", "traveler", "sys"].contains($0.who) && !$0.text.isEmpty }.suffix(2)
    Button { g.showLog = true } label: {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(lines)) { l in Text(who(l) + g.content.sep + l.text).font(.caption).lineLimit(1).foregroundStyle(l.who == "coach" ? Theme.teal : Theme.ink2) }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 10).fill(Theme.paper2.opacity(0.6)))
    }.buttonStyle(.plain).accessibilityIdentifier("log")
  }
  func who(_ l: ChatMsg) -> String { l.who == "coach" ? L("你") : l.who == "sys" ? L("旁白") : m.game.T.name }
}
struct LogList: View {
  @Environment(AppModel.self) var m
  var body: some View {
    let g = m.game
    ScrollViewReader { p in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(g.run?.chat ?? []) { c in
            switch c.who {
            case "coach": HStack { Spacer(minLength: 40); Text(c.text).padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Theme.teal.opacity(0.15))) }
            case "traveler": HStack(alignment: .top) { Art.face(g.who, g.faceOf(c.mood)).resizable().frame(width: 34, height: 34).clipShape(Circle()); Text(c.text).padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color.white)); Spacer(minLength: 30) }
            case "by": Text("\(c.name)\(g.content.sep)\(c.text)").font(.footnote).foregroundStyle(Theme.ink2)
            case "note": NoteCard(msg: c)
            default: Text(c.text).font(.caption).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity)
            }
          }
          Color.clear.frame(height: 1).id("end")
        }.padding(12)
      }.onAppear { p.scrollTo("end") }.onChange(of: g.run?.chat.count) { _, _ in p.scrollTo("end") }
    }
  }
}
struct LogView: View {
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack { LogList().background(Theme.paper).navigationTitle(L("對話紀錄")).navigationBarTitleDisplayMode(.inline)
      .toolbar { Button(L("關閉")) { dismiss() } } }
  }
}
// iPhone Duo 半摺／直向時的「書桌」：筆記本／對話紀錄
struct DeskPane: View {
  @Environment(AppModel.self) var m
  @Binding var tab: Int
  var body: some View {
    VStack(spacing: 8) {
      Picker("", selection: $tab) { Text(L("筆記本")).tag(0); Text(L("對話紀錄")).tag(1) }.pickerStyle(.segmented)
      if tab == 0 { NotebookList(compact: true) } else { LogList() }
    }.padding(.top, 8).frame(maxHeight: .infinity, alignment: .top)
  }
}
