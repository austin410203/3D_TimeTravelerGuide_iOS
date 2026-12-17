import SwiftUI

// 蓋在遊戲畫面上的卡片：早上行程 → 睡前 → 夜晚新聞 → 結局（報紙頭條＋穿越者生活評估書）
struct Overlays: View {
  @Environment(AppModel.self) var m
  var body: some View {
    let g = m.game, ph = g.run?.phase ?? ""
    Group {
      if ph == "morning" { Sheet { MorningCard() } }
      else if ph == "bedtime" && g.fixing == nil && !g.showBook { Sheet { BedtimeCard() } }
      else if ph == "night" { Sheet { NightCard() } }
      else if ph == "ending" || ph == "done" { Sheet { EndingCard() } }
    }.transition(.opacity)
  }
}
struct Sheet<C: View>: View {
  @ViewBuilder var content: C
  var body: some View {
    ZStack {
      Theme.ink.opacity(0.35).ignoresSafeArea()
      ScrollView { content.padding(18).frame(maxWidth: 620).frame(maxWidth: .infinity) }
        .background(RoundedRectangle(cornerRadius: 26).fill(Theme.paper).ignoresSafeArea(edges: .bottom)).padding(.top, 40)
    }
  }
}

struct MorningCard: View {
  @Environment(AppModel.self) var m
  var body: some View { if let r = m.game.run { card(r) } }
  @ViewBuilder func card(_ r: Run) -> some View {
    let g = m.game, c = g.content
    VStack(alignment: .leading, spacing: 14) {
      Text(String(format: L("第 %d 天・早上"), r.day)).font(.caption.bold()).foregroundStyle(Theme.red)
      Text(r.day == 1 ? L("第一天：先活下去") : r.day == c.game.days ? L("最後一天") : L("今日行程")).font(Theme.serif(28, .heavy))
      HStack(alignment: .top, spacing: 10) {
        Art.face(g.who, "amazed").resizable().frame(width: 52, height: 52).clipShape(Circle())
        Text(g.morningLine).font(.callout).padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
      }
      ForEach(Array(r.plan[r.day - 1].enumerated()), id: \.offset) { i, sid in
        let s = c.stext(sid), sc = c.scenario(sid)
        HStack(spacing: 12) {
          Text("\(i + 1)").font(Theme.serif(20, .heavy)).foregroundStyle(Theme.red).frame(width: 24)
          Image(systemName: sceneSymbol(sc.icon)).font(.title3).foregroundStyle(Theme.teal).frame(width: 34)
          VStack(alignment: .leading, spacing: 2) {
            Text("\(s.place)・\(s.title)").font(.headline)
            Text(L("要解釋：") + sc.concepts.map { c.cname($0) }.joined(separator: L("、"))).font(.caption).foregroundStyle(Theme.ink2)
          }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
      }
      Button { Task { await g.startScene() } } label: { Label(L("出發"), systemImage: "figure.walk") }.buttonStyle(InkButton()).accessibilityIdentifier("go")
    }
  }
}

struct BedtimeCard: View {
  @Environment(AppModel.self) var m
  var body: some View { if let r = m.game.run { card(r) } }
  @ViewBuilder func card(_ r: Run) -> some View {
    let g = m.game
    VStack(alignment: .leading, spacing: 12) {
      Text(String(format: L("第 %d 天・夜晚"), r.day)).font(.caption.bold()).foregroundStyle(Theme.red)
      Text(L("睡前")).font(Theme.serif(28, .heavy))
      Text(String(format: L("%@晚上會翻開筆記本，照上面寫的自己出門。寫錯的最容易被拿來用——睡前可以花點數重新解釋。"), g.T.name)).font(.callout).foregroundStyle(Theme.ink2)
      ForEach(g.bedNotes) { e in
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 2) { Text(g.content.cname(e.k)).font(.headline); Text(e.v).font(Theme.serif(15, .regular)).foregroundStyle(Theme.ink2) }
          Spacer(); StampView(g: e.g, comment: e.c)
        }.padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
      }
      Button(String(format: L("打開筆記本糾正（剩 %d 點）"), r.ap)) { g.showBook = true }.buttonStyle(InkButton(kind: "soft")).disabled(r.ap < 1)
      Button { Task { await g.goNight() } } label: { Label(L("睡覺（看看今晚發生什麼）"), systemImage: "moon.zzz.fill") }.buttonStyle(InkButton()).accessibilityIdentifier("sleep")
    }
  }
}

struct NightCard: View {
  @Environment(AppModel.self) var m
  var body: some View { if let r = m.game.run { card(r) } }
  @ViewBuilder func card(_ r: Run) -> some View {
    let g = m.game
    VStack(alignment: .leading, spacing: 12) {
      Text(String(format: L("第 %d 天・深夜快訊"), r.day)).font(.caption.bold()).foregroundStyle(Theme.red)
      if let n = g.nightView {
        if !n.key.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            Text(String(format: L("%@照著這條筆記行動："), g.T.name)).font(.caption).foregroundStyle(Theme.ink2)
            HStack { Text(g.content.cname(n.key) + g.content.sep + n.note).font(.callout.bold()); Spacer(); StampView(g: n.grade) }
          }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        }
        Text(n.headline).font(Theme.serif(26, .heavy)).fixedSize(horizontal: false, vertical: true)
        Rectangle().fill(Theme.ink).frame(height: 2)
        Text(n.story).font(Theme.serif(16, .regular)).fixedSize(horizontal: false, vertical: true)
        HStack { ForEach(n.fx, id: \.k) { c in Text("\(g.content.pack.stats[c.k] ?? c.k) \(c.d > 0 ? "+" : "")\(c.d)").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
          .background(Capsule().fill(((c.k == "favor" ? c.d : -c.d) > 0 ? Theme.teal : Theme.red).opacity(0.15))) } }
        Button(r.day < g.content.game.days ? String(format: L("迎接第 %d 天"), r.day + 1) : L("看三天後的頭條")) { Ads.shared.interstitialIfDue(stop: { m.voice.stop() }); Task { await g.dawn() } }.buttonStyle(InkButton()).accessibilityIdentifier("dawn")
      } else {
        HStack { ProgressView(); Text(String(format: L("%@翻開筆記本，躡手躡腳地出門了……"), g.T.name)).foregroundStyle(Theme.ink2) }.padding(.vertical, 30)
      }
    }
  }
}

struct EndingCard: View {
  @Environment(AppModel.self) var m
  var body: some View {
    let g = m.game
    VStack(alignment: .leading, spacing: 12) {
      if let r = g.endingView {
        let c = g.content, t = c.text(r.who), E = c.pack.endings[r.type]
        HStack { Seal(text: E?.name ?? r.type, size: 20); Text(L("結局")).font(.headline) }
        Text(r.headline).font(Theme.serif(28, .heavy)).fixedSize(horizontal: false, vertical: true)
        Text(r.subhead).font(Theme.serif(17, .semibold)).foregroundStyle(Theme.ink2)
        Rectangle().fill(Theme.ink).frame(height: 2)
        Text(r.story).font(Theme.serif(16, .regular)).fixedSize(horizontal: false, vertical: true)
        Text(t.farewellLabel).font(.caption.bold()).foregroundStyle(Theme.red)
        VStack(alignment: .leading, spacing: 4) { ForEach(r.poem, id: \.self) { Text($0).font(Theme.serif(20, .bold)) } }
        StatsRow(st: r.stats)
        ReportCardView(r: r).padding(.top, 6)
        ShareButtons(r: r)
        Button(L("再帶一次")) { m.voice.stop(); g.run = nil; g.endingView = nil; g.persist(); m.screen = "pick" }.buttonStyle(InkButton(kind: "teal"))
        Button(L("回標題")) { m.voice.stop(); m.screen = "title" }.buttonStyle(InkButton(kind: "soft"))
      } else {
        HStack { ProgressView(); Text(L("頭條排版中，生活評估書撰寫中……")).foregroundStyle(Theme.ink2) }.padding(.vertical, 30)
      }
    }
  }
}
struct StatsRow: View {
  @Environment(AppModel.self) var m
  var st: [String: Int]
  var body: some View {
    HStack { ForEach(["adapt", "viral", "favor", "police"], id: \.self) { k in VStack { Text(k == "adapt" || k == "police" ? "\(st[k] ?? 0)%" : "\(st[k] ?? 0)").font(Theme.serif(20, .heavy)); Text(m.game.content.pack.stats[k] ?? k).font(.caption2).foregroundStyle(Theme.ink2) }.frame(maxWidth: .infinity) } }
      .padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
  }
}

// 筆記本（糾正花 1 點）
struct NotebookList: View {
  @Environment(AppModel.self) var m
  var compact = false
  var body: some View {
    let g = m.game, list = Array((g.run?.notebook ?? []).reversed()), ap = g.run?.ap ?? 0
    ScrollView {
      LazyVStack(spacing: 8) {
        if list.isEmpty { Text(String(format: L("還是空的。帶%@去見識一下現代吧。"), g.T.name)).foregroundStyle(Theme.ink2).padding(30) }
        ForEach(list) { e in
          VStack(alignment: .leading, spacing: 6) {
            HStack { Text(g.content.cname(e.k)).font(.headline); Spacer(); StampView(g: e.g, comment: e.c) }
            Text(e.v).font(Theme.serif(16, .regular))
            HStack {
              Text(String(format: L("第 %d 天・%@"), e.day, g.content.stext(e.sid).place) + (e.fixes > 0 ? String(format: L("・改過 %d 次"), e.fixes) : "")).font(.caption2).foregroundStyle(Theme.ink2)
              Spacer()
              if !e.g.isEmpty && e.g != "right" {
                Button(String(format: L("糾正（剩 %d 點）"), ap)) { g.startFix(e.k) }.font(.caption.bold()).disabled(ap < 1 || g.busy)
              }
            }
          }.padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        }
      }.padding(compact ? 0 : 14)
    }
  }
}
struct BookView: View {
  @Environment(AppModel.self) var m
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 4) {
        Text(String(format: L("%@的認知筆記本：寫的是自己的理解，誤解的會在晚上闖禍。"), m.game.T.name)).font(.footnote).foregroundStyle(Theme.ink2).padding(.horizontal, 16)
        NotebookList()
      }.background(Theme.paper).navigationTitle(L("筆記本")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(L("關閉")) { dismiss() } }
    }
  }
}
