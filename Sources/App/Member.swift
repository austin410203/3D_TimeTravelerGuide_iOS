import SwiftUI
import StoreKit

// 穿越者會員：自動續訂（月／年），StoreKit 2（老闆 2026-12-17 要求加訂閱＋廣告）。
// 會員 = 七位穿越者全部開放＋完全沒有廣告。免費版：李白、拿破崙、居禮夫人三位＋廣告；
// 其他四位可以看一則獎勵廣告「試帶一局」（每天最多 3 次，那一局玩完前都算數）。
@MainActor @Observable final class Member {
  static let shared = Member()
  static let monthly = "com.austin410203.timetravelerguide.member.monthly"
  static let yearly = "com.austin410203.timetravelerguide.member.yearly"
  static let ids = [monthly, yearly]
  static let free: Set<String> = ["libai", "napoleon", "curie"]
  static let privacyURL = URL(string: "https://emptyoffice.app/legal/traveler/privacy.html")!
  static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

  var products: [Product] = []
  var active = false
  var busy = false
  @ObservationIgnored private var updates: Task<Void, Never>?

  init() {
    if Args.member { active = true }
    updates = Task { [weak self] in
      for await r in Transaction.updates {
        if case let .verified(t) = r { await t.finish() }
        await self?.refresh()
      }
    }
    Task { await load() }
  }

  func product(_ id: String) -> Product? { products.first { $0.id == id } }
  // 只在「選穿越者」時檢查；已經開始的一局（包含看廣告試帶的）一律可以玩完
  func unlocked(_ who: String) -> Bool { active || Member.free.contains(who) }

  func load() async {
    if products.isEmpty { products = (try? await Product.products(for: Self.ids)) ?? [] }
    await refresh()
  }
  func refresh() async {
    if Args.member { active = true; return }
    var ok = false
    for await r in Transaction.currentEntitlements {
      guard case let .verified(t) = r, Self.ids.contains(t.productID), t.revocationDate == nil else { continue }
      if let e = t.expirationDate, e < Date() { continue }
      ok = true
    }
    active = ok
    if ok { Ads.shared.memberChanged() }
  }

  enum Outcome { case done, pending, cancelled, failed }
  func buy(_ id: String) async -> Outcome {
    if products.isEmpty { await load() }
    guard let p = product(id) else { return .failed }
    busy = true; defer { busy = false }
    do {
      switch try await p.purchase() {
      case let .success(r):
        guard case let .verified(t) = r else { return .failed }
        await t.finish(); await refresh()
        return .done
      case .pending: return .pending
      case .userCancelled: return .cancelled
      @unknown default: return .failed
      }
    } catch { return .failed }
  }
  func restore() async -> Bool {
    busy = true; defer { busy = false }
    try? await AppStore.sync()
    await refresh()
    return active
  }
  func manage() async {
    if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene { try? await AppStore.showManageSubscriptions(in: scene) }
  }
}

// 會員頁：好處、價格（月／年）、續訂條款、恢復購買、隱私權與使用條款（審核規則 3.1.2）
struct MemberSheet: View {
  @Environment(AppModel.self) var m
  @Environment(\.dismiss) var dismiss
  var member = Member.shared
  @State private var pick = Member.yearly
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack(spacing: -16) {
            ForEach(m.game.content.ids, id: \.self) { id in
              Art.face(id, "delighted").resizable().scaledToFit().frame(width: 58, height: 58).background(Circle().fill(Theme.card)).clipShape(Circle())
                .overlay(Circle().stroke(Theme.paper, lineWidth: 3))
            }
          }.frame(maxWidth: .infinity)
          if member.active {
            Text(L("你已經是會員，謝謝支持。")).font(Theme.serif(20, .heavy))
            Button(L("管理訂閱")) { Task { await member.manage() } }.buttonStyle(InkButton())
          } else {
            Text(L("帶七位穿越者全部活過現代台北。")).font(Theme.serif(21, .heavy)).fixedSize(horizontal: false, vertical: true)
            Text(L("免費版：李白、拿破崙、居禮夫人三位，有廣告；其他四位可以看一則廣告試帶一局。")).font(.footnote).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
              perk(L("七位穿越者全部開放：曹操、諸葛亮、張飛、達文西隨時都能帶"))
              perk(L("完全沒有廣告"))
            }
            plan(Member.yearly, L("年訂閱"), fallback: "NT$490", note: L("最划算"))
            plan(Member.monthly, L("月訂閱"), fallback: "NT$60", note: nil)
            Button { Task { await buy() } } label: {
              ZStack { Text(L("成為會員")).opacity(member.busy ? 0 : 1); if member.busy { ProgressView().tint(.white) } }
            }
            .buttonStyle(InkButton()).accessibilityIdentifier("memberBuy")
            .disabled(member.busy || (member.product(pick) == nil && Args.screen == nil))
            Text(L("訂閱會自動續訂，除非在目前期間結束前至少 24 小時取消。費用在確認購買時向你的 Apple 帳號收取，續訂會在期間結束前 24 小時內收費。可在 iPhone「設定 › Apple 帳號 › 訂閱」管理或取消。"))
              .font(.caption2).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
          }
          HStack(spacing: 14) {
            Button(L("恢復購買")) { Task { let ok = await member.restore(); m.flash(ok ? L("已恢復會員") : L("沒有找到會員訂閱")) } }
            Spacer()
            Link(L("隱私權政策"), destination: Member.privacyURL)
            Link(L("使用條款"), destination: Member.termsURL)
          }.font(.footnote.bold()).tint(Theme.teal).disabled(member.busy)
        }.padding(18)
      }
      .background(Theme.paper)
      .navigationTitle(L("穿越者會員")).navigationBarTitleDisplayMode(.inline)
      .toolbar { Button(L("關閉")) { dismiss() } }
    }
    .task { await member.load() }
  }
  func perk(_ s: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.teal); Text(s).font(.callout).fixedSize(horizontal: false, vertical: true) }
  }
  func plan(_ id: String, _ name: String, fallback: String, note: String?) -> some View {
    let p = member.product(id), on = pick == id
    return Button { pick = id } label: {
      HStack {
        Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.red : Theme.ink2)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(name).font(.headline)
            if let note { Text(note).font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Theme.red)) }
          }
          Text(String(format: id == Member.yearly ? L("%@／年") : L("%@／月"), p?.displayPrice ?? fallback)).font(.subheadline).foregroundStyle(Theme.ink2)
        }
        Spacer()
      }
      .foregroundStyle(Theme.ink).padding(12)
      .background(RoundedRectangle(cornerRadius: 14).fill(on ? Theme.red.opacity(0.08) : Theme.card))
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Theme.red : Theme.line, lineWidth: on ? 2 : 1))
    }.buttonStyle(.plain)
  }
  func buy() async {
    switch await member.buy(pick) {
    case .done: m.flash(L("謝謝支持！七位穿越者都開放了，廣告也關閉了")); dismiss()
    case .pending: m.flash(L("購買等待核准中，核准後會自動生效"))
    case .cancelled: break
    case .failed: m.flash(L("無法完成購買，請稍後再試"))
    }
  }
}
