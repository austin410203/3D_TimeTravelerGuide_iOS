import AVFoundation
import UIKit

// 穿越者的聲音（同網頁版 voice.js 的規則：排隊播，上一句真的播完才輪到下一句；stop() 停掉正在播的並丟掉還沒輪到的）
//  1. 伺服器語音（/api/tts，Google 各語言的男聲／女聲；MeloTTS 是女聲 → 用 AVAudioUnitTimePitch 依角色降音高）
//  2. 連不上就用 iOS 內建語音（AVSpeechSynthesizer，依角色調音高、語速）
// 音效（蓋章、鑼、翻頁、提示）用程式合成，不用音檔。
@MainActor final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  var content: Content?
  var net: Net?
  var apiTts = false
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode(), pitch = AVAudioUnitTimePitch()
  private let fxPlayer = AVAudioPlayerNode()
  private let synth = AVSpeechSynthesizer()
  private var token = 0
  private var tail: Task<Void, Never>? = nil
  private var synthDone: Once? = nil
  private var playDone: Once? = nil

  override init() {
    super.init()
    synth.delegate = self
    engine.attach(player); engine.attach(pitch); engine.attach(fxPlayer)
    engine.connect(player, to: pitch, format: nil)
    engine.connect(pitch, to: engine.mainMixerNode, format: nil)
    engine.connect(fxPlayer, to: engine.mainMixerNode, format: fxFormat)
    // 麥克風、來電、換耳機都會讓 iOS 停掉播放引擎：播之前一定重新確認（停著的引擎叫 play() 會直接閃退）
    let nc = NotificationCenter.default
    nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.engineReset() }
    }
    nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.engineReset() }
    }
  }
  private let fxFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
  // 引擎被系統停掉：正在等播完的那一句直接算播完，下次播之前再重開
  private func engineReset() {
    playDone?.fire(); playDone = nil
  }
  // 確認引擎在跑；開不起來就回 false（語音改用內建語音、音效就不播），絕不在停著的引擎上 play()
  private func ensureRunning() -> Bool {
    if engine.isRunning { return true }
    AudioSessionSetup.activate()
    engine.prepare()
    do { try engine.start() } catch { return false }
    return engine.isRunning
  }

  // 排隊說一句；回傳時這一句已經說完（或被 stop 丟掉）
  func speak(_ text: String, who: String, lang: Lang) async {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
    let my = token, prev = tail
    let task = Task { @MainActor in
      await prev?.value
      guard my == self.token else { return }
      await self.play(t, who: who, lang: lang, token: my)
    }
    tail = task
    await task.value
  }
  func stop() {
    token += 1
    player.stop()
    if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    synthDone?.fire(); synthDone = nil
    playDone?.fire(); playDone = nil
  }

  private func play(_ text: String, who: String, lang: Lang, token my: Int) async {
    let v = content?.traveler(who).voice
    if apiTts, let net, let got = await net.tts(text, who: who, lang: lang), my == token, await playData(got.0, melo: got.1 == "melotts", pitchFactor: v?.pitch ?? 1, token: my) { return }
    guard my == token else { return }
    await say(text, lang: lang, pitchFactor: v?.pitch ?? 1, rate: v?.rate ?? 1, female: content?.traveler(who).female ?? false)
  }
  private func playData(_ d: Data, melo: Bool, pitchFactor: Double, token my: Int) async -> Bool {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ttg-\(UUID().uuidString).\(d.prefix(4) == Data("RIFF".utf8) ? "wav" : "mp3")")
    guard (try? d.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else { return false }
    defer { try? FileManager.default.removeItem(at: url) }
    let fmt = file.processingFormat
    guard fmt.sampleRate > 0, fmt.channelCount > 0, file.length > 0, my == token else { return false }
    // MeloTTS 只有女聲：男性角色降音高（網頁版 pitch.js 同樣的倍率）
    pitch.pitch = melo ? Float(1200 * log2(max(0.5, min(1.5, pitchFactor * 0.72)))) : 0
    player.stop()
    // 換音檔格式：player→pitch→混音器 兩段都用同一個格式重接（混音器自己轉成輸出格式）
    engine.disconnectNodeOutput(player); engine.disconnectNodeOutput(pitch)
    engine.connect(player, to: pitch, format: fmt)
    engine.connect(pitch, to: engine.mainMixerNode, format: fmt)
    guard ensureRunning() else { return false }
    let secs = Double(file.length) / fmt.sampleRate
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
      let once = Once(c)
      playDone = once
      player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in once.fire() }
      player.play()
      // 保險：系統把引擎停掉時完成通知可能永遠不來，最多等音檔長度＋2 秒
      Task { try? await Task.sleep(nanoseconds: UInt64((secs + 2) * 1_000_000_000)); once.fire() }
    }
    if playDone != nil { playDone = nil }
    return true
  }
  private func say(_ text: String, lang: Lang, pitchFactor: Double, rate: Double, female: Bool) async {
    let u = AVSpeechUtterance(string: text)
    let code = ["zh": "zh-TW", "en": "en-US", "ja": "ja-JP", "ko": "ko-KR", "es": "es-ES"][lang.rawValue]!
    let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == code }
    u.voice = voices.first { ($0.gender == .female) == female && $0.quality != .default } ?? voices.first { ($0.gender == .female) == female } ?? AVSpeechSynthesisVoice(language: code)
    u.pitchMultiplier = Float(max(0.6, min(1.6, pitchFactor)))
    u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
    AudioSessionSetup.activate()
    let secs = Double(text.count) * 0.35 / max(0.3, rate) + 4
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
      let once = Once(c)
      synthDone = once
      synth.speak(u)
      Task { try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000)); once.fire() }
    }
  }
  // 每一句自己的 Once：晚到的完成通知只會叫到已經用過的那一個，不會把下一句提早結束、也不會重複 resume
  nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.synthDone?.fire(); self.synthDone = nil } }
  nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.synthDone?.fire(); self.synthDone = nil } }

  // ── 合成音效 ──
  func sfx(_ name: String) {
    guard ensureRunning() else { return }
    let sr = 44100.0
    func tone(_ parts: [(f: Double, dur: Double, amp: Double)], noise: Double = 0, decay: Double = 6) -> AVAudioPCMBuffer? {
      let total = parts.map(\.dur).reduce(0, +), n = AVAudioFrameCount(total * sr)
      guard let b = AVAudioPCMBuffer(pcmFormat: fxFormat, frameCapacity: n) else { return nil }
      b.frameLength = n
      let p = b.floatChannelData![0]
      var i = 0
      for part in parts {
        let m = Int(part.dur * sr)
        for j in 0..<m {
          let t: Double = Double(j) / sr
          let env: Double = exp(-decay * t / part.dur) * min(1.0, t * 400.0)
          let w: Double = 2.0 * Double.pi * part.f * t
          let tonal: Double = env * part.amp * (sin(w) + 0.35 * sin(2.0 * w))
          let hiss: Double = noise > 0 ? noise * env * Double.random(in: -1.0...1.0) : 0.0
          if i < Int(n) { p[i] = Float(tonal + hiss) }
          i += 1
        }
      }
      return b
    }
    let buf: AVAudioPCMBuffer?
    switch name {
    case "stamp": buf = tone([(90, 0.16, 0.5)], noise: 0.25, decay: 9)
    case "gong": buf = tone([(196, 1.4, 0.35)], decay: 3)
    case "chime": buf = tone([(784, 0.22, 0.25), (1046, 0.5, 0.25)], decay: 4)
    case "page": buf = tone([(0.1, 0.25, 0)], noise: 0.18, decay: 5)
    default: buf = tone([(880, 0.09, 0.2)], decay: 5)
    }
    guard let buf, engine.isRunning else { return }
    fxPlayer.scheduleBuffer(buf, at: nil)
    if !fxPlayer.isPlaying { fxPlayer.play() }
  }
}

// continuation 只能 resume 一次（第二次會閃退）：完成通知、逾時、stop() 誰先到誰算
@MainActor final class Once {
  private var c: CheckedContinuation<Void, Never>?
  init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
  nonisolated func fire() { Task { @MainActor in self.c?.resume(); self.c = nil } }
}

// 整個 App 只設定一次音訊模式（播放＋錄音），之後不再切換：切換會讓 iOS 停掉正在跑的引擎
enum AudioSessionSetup {
  @MainActor private static var done = false
  @MainActor static func activate() {
    let s = AVAudioSession.sharedInstance()
    if !done {
      try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .duckOthers])
      done = true
    }
    try? s.setActive(true)
  }
}

enum Haptics {
  @MainActor static func play(_ s: String) {
    switch s {
    case "stamp": UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    case "gong", "chime": UINotificationFeedbackGenerator().notificationOccurred(.success)
    default: UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
  }
}
