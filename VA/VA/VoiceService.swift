//
//  VoiceService.swift
//  VA
//

import AVFoundation
import Observation
import VACore

/// The app-lifetime voice pipeline: microphone capture, speech recognition, the
/// audio session, the sample recorder and the wake word.
///
/// Everything the chat flow drives through the mic is created once, here, and
/// shared by every view. This lets a view be re-created without tearing the
/// pipeline down — the agent stays in its state and the mic keeps running.
/// The state-entry flow that drives the pipeline lives here too, so the views
/// stay presentation-only.
@MainActor
@Observable
final class VoiceService {
  /// The shared event log.
  let log: EventLog
  /// The shared app settings.
  let settings: any AppSettings
  /// The shared audio session model.
  let session: AudioSessionModel
  /// The on-device speech transcriber.
  let speech: SpeechModel
  /// Microphone capture.
  let microphone: Microphone
  /// The sample clip recorder.
  let recorder: ClipRecorder
  /// Wake ring values and history.
  let wakeScores: WakeScoreModel
  /// The wake word feed.
  let wake: WakeFeed

  /// The folder for the current recording session, created on the first sample.
  private var take: URL?
  /// The clip being written between `beginClip` and `endClip`, if any.
  private var openClip: URL?
  /// The reason the last entry was refused, shown in the alert until dismissed.
  var blocked: EntryBlock?
  /// The state the user tried to enter, retried once the model is installed.
  var pendingState: VAState?
  /// Shows the speech model download sheet when entry is refused only for a
  /// missing model.
  var showDownload = false

  init() {
    let log = appLog
    let settings = appSettings
    let session = AudioSessionModel(log: log)
    let speech = SpeechModel(log: log)
    let microphone = Microphone(log: log, session: session)
    let recorder = ClipRecorder(log: log)
    let wakeScores = WakeScoreModel()
    let wake = WakeFeed(
      model: wakeScores,
      log: log,
      agent: voiceAgent,
      settings: settings,
    )
    self.log = log
    self.settings = settings
    self.session = session
    self.speech = speech
    self.microphone = microphone
    self.recorder = recorder
    self.wakeScores = wakeScores
    self.wake = wake
    // Every captured buffer goes to the speech recognizer, the sample recorder
    // and the wake word. Each drops it when idle.
    microphone.onBuffer = { [weak microphone] buffer in
      speech.feed(buffer)
      recorder.capture(buffer)
      wake.feed(buffer)
      wakeScores.ringDb = microphone?.level ?? -160
    }
    wakeScores.onAboveAmbient = { voiceAgent.heard() }
    voiceAgent.send(
      VAEvent(
        action: .set,
        noun: .micAvailable,
        value: microphone.isDenied ? "false" : "true",
      ),
    )
  }

  /// The app's one conversation state, owned by the global voice agent.
  var chatState: VAState { voiceAgent.state }

  /// Whether the mic and speech model can be used right now.
  var availability: Availability {
    Availability(microphone: !microphone.isDenied, speech: speech.availability)
  }

  /// The wake-word setting, read from the same key the views write.
  var enableWakeWord: Bool {
    UserDefaults.standard.bool(forKey: UserDefaultsSettings.enableWakeWordKey)
  }

  /// Arms the recorder for one clip of `label` in the current take. The clip
  /// stays open until `endClip`.
  /// Audio is captured only once the mic is running, so an entry cue played
  /// before that is not recorded.
  func beginClip(_ label: SampleLabel) async -> Bool {
    do {
      let store = SampleStore()
      let current: URL
      if let existing = take {
        current = existing
      } else {
        current = try store.newTake()
        recorder.resetFloor()
      }
      take = current
      let url = try store.nextClipURL(label, in: current)
      openClip = url
      // The listening cue is playing now. Record only after it ends, so the cue
      // is not in the sample.
      await voiceCues.untilSilent()
      guard openClip == url else { return false }
      recorder.start(writingTo: url, label: label)
      return true
    } catch {
      log.info("sample error: \(error.localizedDescription)")
      return false
    }
  }

  /// Closes the open clip. Keeps the file when `keep` is true and it passes
  /// `ClipCheck`, otherwise deletes it.
  /// Returns whether the clip was kept.
  func endClip(keep: Bool) -> Bool {
    let reason = keep ? recorder.rejectionReason() : nil
    if keep, reason == nil {
      recorder.keepClipFrames()
    }
    recorder.stop()
    guard let url = openClip else { return false }
    openClip = nil
    if keep, reason == nil {
      log.info("sample saved: \(url.lastPathComponent)")
      return true
    }
    if let reason {
      log.info("sample rejected: \(reason)")
    }
    try? FileManager.default.removeItem(at: url)
    return false
  }

  /// Moves to a state picked from the icon bar. Inactive goes through the mic
  /// button's path so the agent is disabled too.
  func select(_ target: VAState) {
    if target == .inactive {
      toggleAgent()
    } else {
      enter(target)
    }
  }

  /// Disables or enables the voice agent, then enters the matching state so the
  /// mic and cues follow. Enabling is skipped when entry is refused, so the
  /// agent stays inactive.
  func toggleAgent() {
    if chatState != .inactive {
      voiceAgent.send(VAEvent(action: .disable, noun: .voiceAgent))
      enter(.inactive)
      return
    }
    // Enabling goes to idle, the keyboard-first state.
    let target: VAState = .idle
    let entry = VACore.transition(
      to: target,
      from: chatState,
      availability: availability,
    )
    if entry.block == nil {
      voiceAgent.send(VAEvent(action: .enable, noun: .voiceAgent))
    }
    enter(target)
  }

  /// Enters `state` if the state machine allows it. The mic stops before the
  /// session changes and starts after, so the category change never happens
  /// while capture is running. Then performs the cues.
  func enter(_ state: VAState) {
    let result = VACore.transition(
      to: state,
      from: chatState,
      availability: availability,
    )
    if let refused = result.block {
      log.info("blocked: \(refused)")
      if refused == .speechModelNotInstalled {
        pendingState = state
        showDownload = true
      } else {
        blocked = refused
      }
      // A refused entry keeps the state and plays only its notice.
      for notification in result.step.notifications {
        voiceAgent.send(VAEvent(action: .notify, noun: notification))
      }
    } else {
      voiceAgent.send(VAEvent(
        action: .set,
        noun: .voiceAgentState,
        value: result.step.state.rawValue,
      ))
    }
    let step = result.step
    log.info("state \(chatState) -> \(step.state)")
    if step.state == .inactive {
      microphone.stop()
      speech.stop()
      wake.stop()
    }
    let sessionApplied = Task { await session.apply(step.state) }
    guard step.state != .inactive else { return }
    // Speech recognition runs only while listening. Other states stop it now.
    if step.state == .listening {
      log.info("speech: requested for listening")
    } else {
      log.info("speech: stopped for \(step.state)")
      speech.stop()
    }
    // The mic opens after the entry cue ends, so the recognizer doesn't hear
    // the cue's own speech.
    Task {
      // The mic and recognizer need the session category and activation in
      // place.
      await sessionApplied.value
      await voiceCues.untilSilent()
      // Skip if the chat has moved on while the cue played.
      guard chatState == step.state else { return }
      microphone.start()
      if step.state == .listening { speech.start() }
      // The wake word needs the mic, so it stays off when the mic is denied or
      // the setting is off.
      if enableWakeWord, !microphone.isDenied { wake.start() }
    }
  }
}

/// The app's shared voice pipeline, created once at launch.
@MainActor let voiceService = VoiceService()
