import Foundation

// 連 Worker（https://traveler.emptyoffice.app）：/api/health、/api/llm（Claude Haiku，金鑰只在伺服器）、/api/tts（Google 語音）。
// 連不上、伺服器還沒開放 App 連線（內部測試鎖 401）、超過每日上限 → 遊戲自動改用離線劇本，照樣能玩完。
final class Net: Sendable {
  static let base = URL(string: "https://traveler.emptyoffice.app")!
  private let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 20
    return URLSession(configuration: c)
  }()

  struct Health { var state: String; var tts: Bool }
  func health() async -> Health {
    var r = URLRequest(url: Self.base.appendingPathComponent("api/health")); r.timeoutInterval = 6
    guard let res = try? await session.data(for: r), let h = res.1 as? HTTPURLResponse else { return Health(state: "offline", tts: false) }
    let d = res.0
    if h.statusCode == 401 { return Health(state: "locked", tts: false) }
    struct J: Decodable { let live: Bool?; let tts: Bool? }
    guard h.statusCode == 200, let j = try? JSONDecoder().decode(J.self, from: d) else { return Health(state: "offline", tts: false) }
    return Health(state: j.live == true ? "live" : "offline", tts: j.tts == true)
  }

  func llm(_ q: LLMReq) async -> Data? {
    var r = URLRequest(url: Self.base.appendingPathComponent("api/llm"))
    r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.httpBody = try? JSONEncoder().encode(q)
    guard let res = try? await session.data(for: r), (res.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return res.0
  }

  // 回傳音檔＋引擎名稱（melotts 是女聲，要在手機上變聲）
  func tts(_ text: String, who: String, lang: Lang) async -> (Data, String)? {
    var r = URLRequest(url: Self.base.appendingPathComponent("api/tts"))
    r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.timeoutInterval = 8
    r.httpBody = try? JSONSerialization.data(withJSONObject: ["text": text, "who": who, "lang": lang.rawValue])
    guard let res = try? await session.data(for: r), let h = res.1 as? HTTPURLResponse, h.statusCode == 200, res.0.count > 500 else { return nil }
    return (res.0, h.value(forHTTPHeaderField: "X-TTS-Engine") ?? "")
  }
}
