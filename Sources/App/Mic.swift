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
    let s = AVAudioSession.sharedInstance()
    try? s.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
    try? s.setActive(true)
    let input = engine.inputNode, fmt = input.outputFormat(forBus: 0)
    input.removeTap(onBus: 0)
    input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf) }
    engine.prepare()
    do { try engine.start() } catch { status = "unavailable"; held = false; return }
    listening = true
    if !held { end() }
    task = rec.recognitionTask(with: req) { [weak self] result, err in
      let t = result?.bestTranscription.formattedString, final = result?.isFinal ?? false
      Task { @MainActor in
        guard let self else { return }
        if let t { self.text = t }
        if final || err != nil { self.finish() }
      }
    }
  }
  func end() {
    held = false
    guard listening else { return }
    request?.endAudio()
    // 等最後的辨識結果（最多 1.5 秒）
    Task { try? await Task.sleep(nanoseconds: 1_500_000_000); finish() }
  }
  private func finish() {
    guard listening else { return }
    listening = false
    engine.stop(); engine.inputNode.removeTap(onBus: 0)
    task?.cancel(); task = nil; request = nil
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    onFinish(text)
  }
}
