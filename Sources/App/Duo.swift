import SwiftUI
import UIKit

// iPhone Duo（iOS 27.1 的 reserved region .division＝摺痕）：
//   攤平 flat  → 滿版（舞台跨過摺痕），HUD 和文字避開摺痕
//   半摺 table → 上半＝舞台（穿越者、台詞、筆記卡）；下半＝書桌（筆記本／對話紀錄分頁＋輸入框＋大麥克風）
//   直向 book  → 左頁＝舞台＋輸入；右頁＝筆記本／對話紀錄
// 雲端模擬器還沒有 iOS 27.1：啟動參數 -duo flat|table|book（-fold＝table）模擬摺痕。
enum DuoMode: Equatable { case none, flat(CGRect), table(CGRect), book(CGRect) }

final class DuoProbe: UIView {
  var onChange: (DuoMode) -> Void = { _ in }
  private var last: DuoMode? = nil
  override func layoutSubviews() {
    super.layoutSubviews()
    let m = read()
    if m != last { last = m; let cb = onChange; DispatchQueue.main.async { cb(m) } }
  }
  func read() -> DuoMode {
    let W = bounds.width, H = bounds.height
    guard W > 0, H > 0 else { return .none }
    let vband = CGRect(x: W / 2 - 20, y: 0, width: 40, height: H), hband = CGRect(x: 0, y: H / 2 - 20, width: W, height: 40)
    switch Args.duo {
    case "table": return .table(hband)
    case "book": return .book(vband)
    case "flat": return .flat(W > H ? vband : hband)
    default: break
    }
    #if canImport(UIKit, _version: 9127.0.85)   // iOS 27.1 SDK（Xcode 27.1）才編得到 Duo 的 API
    if #available(iOS 27.1, *) {
      if let r = reservedRegions(kind: .division, options: [.includeInactive]).first {
        let f = r.frame
        if !r.isActive { return .flat(f) }
        return f.width > f.height ? .table(f) : .book(f)
      }
    }
    #endif
    return .none
  }
}
struct DuoReader: UIViewRepresentable {
  @Binding var mode: DuoMode
  func makeUIView(context: Context) -> DuoProbe { let v = DuoProbe(); v.isUserInteractionEnabled = false; v.backgroundColor = .clear; v.onChange = { mode = $0 }; return v }
  func updateUIView(_ v: DuoProbe, context: Context) { v.onChange = { mode = $0 } }
}
// 攤平時摺痕畫一條淡淡的線（模擬參數時看得出位置）
struct CreaseMark: View {
  var r: CGRect
  var body: some View {
    Rectangle().fill(Theme.ink.opacity(Args.duo != nil ? 0.08 : 0)).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY).allowsHitTesting(false)
  }
}
