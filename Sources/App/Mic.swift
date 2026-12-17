import AVFoundation
import Speech

// 按住說話（公司規則：圓形 ≥72pt、在輸入框下方正中間、按下變色）。辨識結果只放進可編輯的輸入框，玩家改完自己按送出。
// 有裝置上辨識就用裝置上的（不上傳）；沒有就用 Apple 的語音辨識服務（第一次會跳出系統授權）。
@MainActor @Observable final class Mic {
  var listening = false
  var text = ""
  var status = "idle"        // idle | denied | unavailable
  private var recognizer: SFSpeechRecognizer?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private let engine = AVAudioEngine()
  var onFinish: (String) -> Void = { _ in }
  private var held = false        // 手指還按著（放開時還沒開始錄，就不要開始）
  private var cfgObs: NSObjectProtocol?
  private var gen = 0             // 第幾次錄音：上一次晚到的「結束」不能關掉這一次

  static func locale(_ l: Lang) -> Locale { Locale(identifier: ["zh": "zh-TW", "en": "en-US", "ja": "ja-JP", "ko": "ko-KR", "es": "es-ES"][l.rawValue]!) }

  func begin(lang: Lang) async {
    guard !listening, !held else { return }   // 拖曳時 onChanged 會一直觸發，只開始一次
    held = true
    let auth = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
    guard auth == .authorized else { status = "denied"; held = false; return }
    let micOK = await AVAudioApplication.requestRecordPermission()
    guard micOK else { status = "denied"; held = false; return }
    guard let rec = SFSpeechRecognizer(locale: Self.locale(lang)), rec.isAvailable else { status = "unavailable"; held = false; return }
    recognizer = rec; status = "idle"; text = ""
    let req = SFSpeechAudioBufferRecognitionRequest()
    req.shouldReportPartialResults = true
    if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
    request = req
    // 音訊模式整個 App 只設一次（播放＋錄音），這裡不再切換：切換會讓播放引擎被系統停掉
    AudioSessionSetup.activate()
    let input = engine.inputNode, fmt = input.outputFormat(forBus: 0), hw = input.inputFormat(forBus: 0)
    // 沒有可用的麥克風格式（來電中、被別的 App 佔用），或硬體取樣率跟 tap 格式不同（換耳機、播放中改了取樣率）時
    // installTap / start 會直接閃退 → 先檢查，不合就這次不錄
    guard fmt.sampleRate > 0, fmt.channelCount > 0, hw.sampleRate > 0, hw.sampleRate == fmt.sampleRate else { status = "unavailable"; held = false; request = nil; return }
    input.removeTap(onBus: 0)
    input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf) }
    engine.prepare()
    do { try engine.start() } catch { input.removeTap(onBus: 0); status = "unavailable"; held = false; request = nil; return }
    gen += 1
    let my = gen
    // 錄音中換了音訊路線（拔耳機、來電）：引擎會被停掉，馬上收尾，不要再碰舊的 tap
    if cfgObs == nil {
      cfgObs = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
        Task { @MainActor in self?.finish() }
      }
    }
    listening = true
    task = rec.recognitionTask(with: req) { [weak self] result, err in
      let t = result?.bestTranscription.formattedString, final = result?.isFinal ?? false
      Task { @MainActor in
        guard let self, self.gen == my else { return }
        if let t { self.text = t }
        if final || err != nil { self.finish() }
      }
    }
    if !held { end() }
  }
  func end() {
    held = false
    guard listening else { return }
    request?.endAudio()
    // 等最後的辨識結果（最多 1.5 秒）
    let my = gen
    Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if gen == my { finish() } }
  }
  private func finish() {
    guard listening else { return }
    listening = false
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
    task?.cancel(); task = nil; request = nil
    onFinish(text)
  }
}
