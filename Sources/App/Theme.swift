import SwiftUI
import UIKit

// 宣紙／墨／朱印＋捷運青綠（同網頁版 css/style.css）
enum Theme {
  static let paper = Color(hex: 0xF4ECDC), paper2 = Color(hex: 0xEADFC8), card = Color(hex: 0xFBF7EE)
  static let ink = Color(hex: 0x231D18), ink2 = Color(hex: 0x5E5348), line = Color(hex: 0xCDBF9F)
  static let red = Color(hex: 0xC4372C), teal = Color(hex: 0x127F7A), mint = Color(hex: 0x1FB3A9), gold = Color(hex: 0xB88A2E)
  static func grade(_ g: String) -> Color { g == "right" ? teal : g == "partial" ? gold : g == "wrong" ? red : ink2 }
  static func serif(_ s: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: s, weight: w, design: .serif) }
}
extension Color {
  init(hex: UInt32, a: Double = 1) { self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: a) }
}

// 角色圖（Resources/Art/<id>_<mood>.webp，Gemini 畫的表情表切出來）
enum Art {
  @MainActor private static var cache: [String: UIImage] = [:]
  @MainActor static func image(_ name: String) -> UIImage? {
    if let i = cache[name] { return i }
    let url = Bundle.main.resourceURL!.appendingPathComponent("Art/\(name).webp")
    guard let i = UIImage(contentsOfFile: url.path) else { return nil }
    cache[name] = i; return i
  }
  @MainActor static func portrait(_ id: String, _ mood: String) -> Image { Image(uiImage: image("\(id)_\(mood)") ?? image("\(id)_idle") ?? UIImage()) }
  @MainActor static func face(_ id: String, _ mood: String) -> Image { Image(uiImage: image("\(id)_face_\(mood)") ?? image("\(id)_face_idle") ?? UIImage()) }
}

// 情境圖示（網頁版的 SVG 圖示 → SF Symbols）
func sceneSymbol(_ icon: String) -> String {
  ["phone": "iphone", "train": "tram.fill", "cart": "cart.fill", "bike": "bicycle", "store": "storefront.fill", "camera": "camera.fill",
   "mic": "music.mic", "brief": "briefcase.fill", "book": "book.fill", "moon": "moon.stars.fill", "eye": "video.fill", "museum": "building.columns.fill",
   "cloud": "cloud.sun.rain.fill", "pin": "map.fill", "bowl": "takeoutbag.and.cup.and.straw.fill", "dumbbell": "dumbbell.fill", "plane": "airplane",
   "pad": "gamecontroller.fill", "drone": "paperplane.fill", "print": "printer.fill", "flask": "flask.fill", "sun": "sun.max.fill"][icon] ?? "sparkles"
}

// 按鈕樣式
struct InkButton: ButtonStyle {
  var kind = "main"   // main（朱紅）| soft（宣紙）| teal
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 12).padding(.vertical, 13).frame(maxWidth: .infinity)
      .foregroundStyle(kind == "soft" ? Theme.ink : .white)
      .background(RoundedRectangle(cornerRadius: 14).fill(kind == "main" ? Theme.red : kind == "teal" ? Theme.teal : Theme.card))
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink.opacity(kind == "soft" ? 0.25 : 0), lineWidth: 1.5))
      .opacity(c.isPressed ? 0.75 : 1).scaleEffect(c.isPressed ? 0.98 : 1)
  }
}
struct Card<C: View>: View {
  @ViewBuilder var content: C
  var body: some View {
    content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 1))
  }
}
struct Seal: View {
  var text: String; var size: CGFloat = 15
  var body: some View {
    Text(text).font(Theme.serif(size, .heavy)).foregroundStyle(Theme.red).padding(.horizontal, 8).padding(.vertical, 4)
      .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.red, lineWidth: 2)).rotationEffect(.degrees(-4))
  }
}
struct StampView: View {
  var g: String, comment: String = ""
  @Environment(AppModel.self) var m
  var body: some View {
    HStack(spacing: 6) {
      if g.isEmpty { Text(L("批改中")).font(.caption.bold()).foregroundStyle(Theme.ink2).padding(.horizontal, 6).padding(.vertical, 2).overlay(Capsule().stroke(Theme.ink2.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3]))) }
      else {
        Text(m.game.content.pack.grades[g] ?? g).font(Theme.serif(13, .heavy)).foregroundStyle(Theme.grade(g)).padding(.horizontal, 6).padding(.vertical, 2)
          .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.grade(g), lineWidth: 1.8)).rotationEffect(.degrees(-6))
        if !comment.isEmpty { Text(comment).font(.caption).foregroundStyle(Theme.red) }
      }
    }
  }
}
