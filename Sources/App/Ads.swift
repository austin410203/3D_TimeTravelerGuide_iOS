import SwiftUI
import GoogleMobileAds
import UserMessagingPlatform

// 免費版廣告（公司規則 Company/playbooks/ads-monetization.md；會員完全沒有廣告）。照王牌酒保 iOS 的做法：
// - 橫幅：只在標題、選穿越者畫面底部（遊玩中、卡片、輸入框旁邊都沒有）
// - 插頁：夜晚新聞看完按「迎接第 N 天」時偶爾一則；開 App 前 3 分鐘不出現、至少間隔 3 分鐘、每次開 App 最多 4 則
// - 獎勵：玩家自己按「看廣告試帶一局」解鎖一位會員穿越者，每天最多 3 次
// 先跑 Google 的同意訊息（UMP），不跳 Apple 的「允許追蹤」、不用 IDFA。TestFlight／除錯版一律 Google 測試廣告；截圖模式不放廣告。
@MainActor @Observable final class Ads {
  static let shared = Ads()
  var ready = false
  var rewardReady = false
  @ObservationIgnored private var starting = false
  @ObservationIgnored private var interstitial: GADInterstitialAd?
  @ObservationIgnored private var rewarded: GADRewardedAd?
  @ObservationIgnored private let launched = Date()
  @ObservationIgnored private var lastInterstitial: Date?
  @ObservationIgnored private var interstitialCount = 0
  @ObservationIgnored private let delegate = FullScreenDelegate()

  static var testBuild: Bool {
    #if DEBUG
    return true
    #else
    return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    #endif
  }
  private static func unit(_ key: String, test: String) -> String? {
    if testBuild { return test }
    let s = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespaces)
    return s.hasPrefix("ca-app-pub-") ? s : nil
  }
  static var bannerID: String? { unit("TTGAdBannerID", test: "ca-app-pub-3940256099942544/2435281174") }
  static var interstitialID: String? { unit("TTGAdInterstitialID", test: "ca-app-pub-3940256099942544/4411468910") }
  static var rewardedID: String? { unit("TTGAdRewardedID", test: "ca-app-pub-3940256099942544/1712485313") }

  var showsAds: Bool { !Member.shared.active && Args.screen == nil }

  func start() {
    guard showsAds, !ready, !starting else { return }
    starting = true
    UMPConsentInformation.sharedInstance.requestConsentInfoUpdate(with: UMPRequestParameters()) { error in
      Task { @MainActor in
        if error != nil { self.finish(error: true); return }
        guard let vc = Ads.top() else { self.finish(error: false); return }
        UMPConsentForm.loadAndPresentIfRequired(from: vc) { err in Task { @MainActor in self.finish(error: err != nil) } }
      }
    }
  }
  private func finish(error: Bool) {
    starting = false
    let info = UMPConsentInformation.sharedInstance
    // 不需要同意的地區（台灣等）拿不到同意訊息也照常；需要同意但還沒同意就不放廣告
    guard info.canRequestAds || (error && info.consentStatus != .required) else { return }
    GADMobileAds.sharedInstance().requestConfiguration.maxAdContentRating = .general
    GADMobileAds.sharedInstance().start(completionHandler: nil)
    ready = true
    loadInterstitial(); loadRewarded()
  }
  func memberChanged() { if Member.shared.active { interstitial = nil; rewarded = nil; rewardReady = false } }

  var hasPrivacyOptions: Bool { ready && UMPConsentInformation.sharedInstance.privacyOptionsRequirementStatus == .required }
  func showPrivacyOptions() { if let vc = Ads.top() { UMPConsentForm.presentPrivacyOptionsForm(from: vc) { _ in } } }

  // MARK: 插頁（迎接新的一天時）
  private func loadInterstitial() {
    guard showsAds, let id = Ads.interstitialID else { return }
    GADInterstitialAd.load(withAdUnitID: id, request: GADRequest()) { ad, _ in Task { @MainActor in self.interstitial = ad } }
  }
  /// 不符合頻率規則就什麼都不做（不會卡住遊戲）
  func interstitialIfDue(stop: () -> Void) {
    guard showsAds, ready, let ad = interstitial, let vc = Ads.top() else { return }
    let now = Date()
    guard now.timeIntervalSince(launched) > 180, interstitialCount < 4 else { return }
    if let l = lastInterstitial, now.timeIntervalSince(l) < 180 { return }
    lastInterstitial = now; interstitialCount += 1; interstitial = nil
    stop()
    ad.present(fromRootViewController: vc)
    loadInterstitial()
  }

  // MARK: 獎勵：看完試帶一位會員穿越者一局（每天最多 3 次）
  static let trialMax = 3
  private var day: String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }
  var trialsLeft: Int {
    let used = UserDefaults.standard.string(forKey: "ttg.trialDay") == day ? UserDefaults.standard.integer(forKey: "ttg.trials") : 0
    return max(0, Ads.trialMax - used)
  }
  private func loadRewarded() {
    guard showsAds, let id = Ads.rewardedID else { return }
    GADRewardedAd.load(withAdUnitID: id, request: GADRequest()) { ad, _ in Task { @MainActor in self.rewarded = ad; self.rewardReady = ad != nil } }
  }
  /// 看完回 true（才算一次）
  func watchForTrial(stop: () -> Void) async -> Bool {
    guard trialsLeft > 0, showsAds, let ad = rewarded, let vc = Ads.top() else { return false }
    rewarded = nil; rewardReady = false
    stop()
    let earned: Bool = await withCheckedContinuation { cont in
      var got = false, done = false
      delegate.onDismiss = { if !done { done = true; cont.resume(returning: got) } }
      ad.fullScreenContentDelegate = delegate
      ad.present(fromRootViewController: vc) { got = true }
    }
    if earned {
      let used = Ads.trialMax - trialsLeft + 1
      UserDefaults.standard.set(day, forKey: "ttg.trialDay"); UserDefaults.standard.set(used, forKey: "ttg.trials")
    }
    loadRewarded()
    return earned
  }

  static func top() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    var vc = scene?.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene?.windows.first?.rootViewController
    while let p = vc?.presentedViewController { vc = p }
    return vc
  }
}

final class FullScreenDelegate: NSObject, GADFullScreenContentDelegate {
  var onDismiss: (() -> Void)?
  func adDidDismissFullScreenContent(_ ad: GADFullScreenPresentingAd) { let f = onDismiss; onDismiss = nil; f?() }
  func ad(_ ad: GADFullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) { let f = onDismiss; onDismiss = nil; f?() }
}

/// 標題、選穿越者畫面底部的橫幅＋「移除廣告」。會員、還沒同意、沒有廣告單元時整條不出現。
struct AdBanner: View {
  @Environment(AppModel.self) var m
  var ads = Ads.shared
  @State private var failed = false
  @State private var height: CGFloat = GADCurrentOrientationAnchoredAdaptiveBannerAdSizeWithWidth(min(UIScreen.main.bounds.width, 560)).size.height
  var body: some View {
    // 外層一定要有實體畫面，空的 Group 不會觸發 onAppear（Cardbay build 7 的坑）
    VStack(spacing: 2) {
      Color.clear.frame(height: 0)
      if ads.showsAds && ads.ready && Ads.bannerID != nil && !failed {
        HStack { Spacer(); Button(L("移除廣告")) { m.showMember = true }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink2) }
        GeometryReader { g in BannerView(width: g.size.width, failed: $failed, height: $height) }
          .frame(height: height).accessibilityIdentifier("adBanner")
      }
    }
    .onAppear { Ads.shared.start() }
  }
}

private struct BannerView: UIViewRepresentable {
  let width: CGFloat
  @Binding var failed: Bool
  @Binding var height: CGFloat
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIView(context: Context) -> GADBannerView {
    let v = GADBannerView(adSize: GADCurrentOrientationAnchoredAdaptiveBannerAdSizeWithWidth(max(width, 320)))
    v.adUnitID = Ads.bannerID
    v.delegate = context.coordinator
    v.rootViewController = Ads.top()
    v.load(GADRequest())
    return v
  }
  func updateUIView(_ v: GADBannerView, context: Context) {}
  final class Coordinator: NSObject, GADBannerViewDelegate {
    let parent: BannerView
    init(_ p: BannerView) { parent = p }
    func bannerViewDidReceiveAd(_ b: GADBannerView) { parent.height = max(32, b.adSize.size.height) }
    func bannerView(_ b: GADBannerView, didFailToReceiveAdWithError error: Error) { parent.failed = true }
  }
}
