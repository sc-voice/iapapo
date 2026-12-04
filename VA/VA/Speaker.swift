//
//  Speaker.swift
//  VA
//

import AVFoundation
import VACore

/// Speaks short confirmations on device with `AVSpeechSynthesizer`.
final class Speaker {
  private let synthesizer = AVSpeechSynthesizer()
  /// Reports when each utterance ends, so the caller can leave `.speaking`.
  private let finishDelegate = SpeechFinishDelegate()
  private let log: EventLog
  private let settings: any AppSettings
  /// Fallback voice when Settings has none: the Siri en-US female voice, or the
  /// highest-quality installed en-US voice as `scv-app` picks by quality
  /// (https://github.com/sc-voice/scv-app).
  private static let defaultVoice: AVSpeechSynthesisVoice? =
    AVSpeechSynthesisVoice(
      identifier: "com.apple.ttsbundle.siri_female_en-US_compact",
    )
    ?? AVSpeechSynthesisVoice.speechVoices()
    .filter { $0.language == "en-US" }
    .max { $0.quality.rawValue < $1.quality.rawValue }
    ?? AVSpeechSynthesisVoice(language: "en-US")

  /// The voice `say` uses, read from the settings on each call so changes apply
  /// at once.
  var voice: AVSpeechSynthesisVoice? {
    if let id = settings.voiceIdentifier,
       let saved = AVSpeechSynthesisVoice(identifier: id)
    {
      return saved
    }
    return Self.defaultVoice
  }

  /// - Parameters:
  ///   - log: records each phrase spoken.
  ///   - settings: supplies the voice identifier.
  init(log: EventLog, settings: any AppSettings) {
    self.log = log
    self.settings = settings
    synthesizer.delegate = finishDelegate
  }

  /// Every installed English voice, sorted by name, for the voice picklist.
  static var englishVoices: [AVSpeechSynthesisVoice] {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix("en") }
      .sorted { $0.name < $1.name }
  }

  /// Whether the voice is a Siri voice, by name or identifier.
  private static func isSiri(_ voice: AVSpeechSynthesisVoice) -> Bool {
    voice.name.localizedCaseInsensitiveContains("siri")
      || voice.identifier.localizedCaseInsensitiveContains("siri")
  }

  /// Speaks `text` now, interrupting any speech already playing.
  /// - Parameters:
  ///   - text: the words to speak.
  ///   - onFinish: called when this utterance finishes or is cancelled.
  func say(_ text: String, onFinish: (() -> Void)? = nil) {
    log.info("speak: \(text)")
    finishDelegate.onFinish = onFinish
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    synthesizer.speak(utterance)
  }
}

/// Calls the pending `onFinish` once, when the synthesizer finishes or cancels
/// an utterance.
private final class SpeechFinishDelegate: NSObject,
  AVSpeechSynthesizerDelegate
{
  /// The callback for the utterance in progress, cleared after it runs.
  var onFinish: (() -> Void)?

  func speechSynthesizer(
    _: AVSpeechSynthesizer,
    didFinish _: AVSpeechUtterance,
  ) {
    finish()
  }

  func speechSynthesizer(
    _: AVSpeechSynthesizer,
    didCancel _: AVSpeechUtterance,
  ) {
    finish()
  }

  private func finish() {
    let action = onFinish
    onFinish = nil
    action?()
  }
}

/// Speaks the acknowledgement of a wake word. Other actions are ignored.
extension Speaker: VAActor {
  func perform(_ event: VAEvent) async {
    guard event.action == .done, event.noun == .wakeup else { return }
    say("Hello!")
  }
}
