//
//  ContentView.swift
//  VA
//
//  Created by Visakha on 10/29/26.
//

import AVFoundation
import SwiftUI
import VACore
#if canImport(UIKit)
import UIKit
#endif

/// Root view with Developer and Model tabs.
struct ContentView: View {
  /// The app's one conversation state, owned by the global voice agent.
  private var chatState: VAState { voiceAgent.state }

  private var log: EventLog { voiceService.log }
  private var cues: CuePlayer { voiceCues }
  private var session: AudioSessionModel { voiceService.session }
  private var microphone: Microphone { voiceService.microphone }
  private var speech: SpeechModel { voiceService.speech }
  private var wakeScores: WakeScoreModel { voiceService.wakeScores }
  private var speaker: Speaker { voiceSpeaker }
  /// Shown at launch when there are no providers and Apple Intelligence is not
  /// active.
  @State private var showAppleAlert = false
  @Environment(\.scenePhase) private var scenePhase


  /// The name the user sees under the app icon. Read from the bundle, not the
  /// internal target name.
  private var appName: String {
    Bundle.main
      .object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "this app"
  }

  /// Alert title for a refused entry.
  private func blockTitle(_ block: EntryBlock) -> String {
    switch block {
    case .speechUnavailable: "Speech model unavailable"
    case .speechModelNotInstalled: "Speech model needed"
    }
  }

  /// Alert message for a refused entry, with the fix for that blocker.
  private func blockMessage(_ block: EntryBlock) -> String {
    switch block {
    case .speechUnavailable:
      "Speech recognition isn't available for \(speech.locale.identifier) on this device. Change the device language in Settings → General → Language & Region."
    case .speechModelNotInstalled:
      "The \(speech.locale.identifier) speech model needs to be downloaded before \(appName) can listen."
    }
  }

  var body: some View {
    TabView {
      Tab("Developer", systemImage: "hammer") {
        BackgroundWrapper {
          DeveloperView(
            chatState: chatState,
            microphone: microphone,
            cues: cues,
            log: log,
            session: session,
            speech: speech,
            wakeScores: wakeScores,
            speaker: speaker,
            prompt: speech.transcript,
            onSelect: { voiceService.enter($0) },
            onBeginClip: { await voiceService.beginClip($0) },
            onEndClip: { voiceService.endClip(keep: $0) },
          )
        }
      }
      Tab("Model", systemImage: "rectangle.stack") {
        BackgroundWrapper(blur: tabBackgroundBlur) {
          ModelView()
        }
      }
    }
    .onChange(of: microphone.isDenied) { _, denied in
      voiceAgent.send(VAEvent(action: .set, noun: .micAvailable,
                              value: denied ? "false" : "true"))
    }
    .onReceive(NotificationCenter.default
      .publisher(for: AVAudioSession.routeChangeNotification))
    { note in
      let raw = note
        .userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
      let routeReason = AVAudioSession.RouteChangeReason(rawValue: raw)
      let reason: String = routeReason.map { String(
        describing: $0,
      ) } ?? "\(raw)"
      log.info("route change: \(reason)")
      session.refresh()
    }
    // Life-cycle notifications (iOS 27+): a system deactivation starts an
    // interruption, and a resumption recommendation ends it.
    .onReceive(NotificationCenter.default
      .publisher(for: AVAudioSession.didBecomeInactiveNotification))
    { note in
      guard let context = note.userInfo?[AVAudioSession.deactivationContextKey]
        as? AVAudioSession.DeactivationContext,
        context.source == .system
      else { return }
      log.info("interruption: began")
      session.setInterrupted(true)
    }
    .onReceive(NotificationCenter.default
      .publisher(for: AVAudioSession.resumptionRecommendationNotification))
    { _ in
      log.info("interruption: resumption recommended")
      session.setInterrupted(false)
    }
    .onReceive(NotificationCenter.default
      .publisher(for: AVAudioSession.mediaServicesWereResetNotification))
    { _ in
      session.mediaServicesWereReset()
    }
    .task {
      await speech.refreshStatus()
      // With no providers and Apple Intelligence not active, ask the user to
      // enable it.
      if LLMProviderStore.load().isEmpty,
         AppleFoundationModelsClient.unavailableMessage != nil
      {
        showAppleAlert = true
      }
    }
    .alert(
      "Enable Apple Intelligence in Settings.",
      isPresented: $showAppleAlert,
    ) {
      Button("OK") {}
    }
    .modifier(ImportProjectModifier())
    .onChange(of: scenePhase) { _, phase in
      // Permission can change in Settings while the app is away, so re-read on
      // return.
      if phase == ScenePhase.active {
        session.refresh()
      }
    }
    .alert(
      voiceService.blocked.map(blockTitle) ?? "",
      isPresented: Binding(
        get: { voiceService.blocked != nil },
        set: { if !$0 { voiceService.blocked = nil } },
      ),
    ) {
      Button("OK") {}
    } message: {
      Text(voiceService.blocked.map(blockMessage) ?? "")
    }
    .sheet(isPresented: Binding(
      get: { voiceService.showDownload },
      set: { voiceService.showDownload = $0 },
    )) {
      SpeechDownloadView(
        speech: speech,
        message: blockMessage(.speechModelNotInstalled),
      ) {
        voiceService.showDownload = false
        if let target = voiceService.pendingState {
          voiceService.pendingState = nil
          voiceService.enter(target)
        }
      }
    }
  }
}


/// Live view of the state machine, microphone, speaker, and current prompt.
/// The ChatState picker enters the chosen state through `transition(to:)`.
struct DeveloperView: View {
  let chatState: VAState
  let microphone: Microphone
  let cues: CuePlayer
  let log: EventLog
  let session: AudioSessionModel
  let speech: SpeechModel
  let wakeScores: WakeScoreModel
  let speaker: Speaker
  let prompt: String
  let onSelect: (VAState) -> Void
  let onBeginClip: (SampleLabel) async -> Bool
  let onEndClip: (Bool) -> Bool
  /// Whether the training wizard sheet is open.
  @State private var showWizard = false

  /// Green while capturing, gray when off. Off is a normal state, not an error.
  private var micColor: Color {
    microphone.isOn ? .green : .gray
  }

  /// Green when installed or available, red when this locale has no model, gray
  /// while unknown or downloading.
  private var speechModelColor: Color {
    switch speech.modelStatus {
    case "installed", "supported": .green
    case "unsupported": .red
    default: .gray
    }
  }

  /// Green when granted, red when denied since that blocks listening, gray when
  /// not yet answered.
  private var micPermissionColor: Color {
    switch session.micPermission {
    case "granted": .green
    case "denied": .red
    default: .gray
    }
  }

  /// Every ChatState the developer can enter.
  private static let states: [VAState] = [
    .inactive,
    .idle,
    .listening,
    .thinking,
    .speaking,
  ]

  var body: some View {
    HStack(alignment: .top) {
      Form {
        stateSection
        samplesSection
      }
      .frame(maxWidth: .infinity)
      // Log and prompt share the right side equally.
      VStack(spacing: 0) {
        logSection
          .frame(maxHeight: .infinity)
        promptSection
          .frame(maxHeight: .infinity)
      }
      .frame(maxWidth: .infinity)
    }
    .blur(radius: showWizard ? 4 : 0)
    .animation(.default, value: showWizard)
    .sheet(isPresented: $showWizard) {
      TrainingWizard(
        microphoneOn: microphone.isOn,
        level: microphone.level,
        wakeScore: wakeScores.shown,
        wakeWord: wakeScores.wakeWord,
        ambientDb: wakeScores.ambientDb,
        windowDb: wakeScores.windowDb,
        gateOpen: wakeScores.gateOpen,
        micHistory: wakeScores.micHistory,
        scoreHistory: wakeScores.scoreHistory,
        wakeHistory: wakeScores.wakeHistory,
        transcript: prompt,
        onEnter: onSelect,
        onBeginClip: onBeginClip,
        onEndClip: onEndClip,
      ) {
        showWizard = false
      }
      .presentationSizing(.fitted)
    }
  }

  private var logSection: some View {
    VStack(alignment: .leading) {
      Text("Event Log")
        .vaStyle(.heading)
        .padding(.top)
      // Oldest entry at the top; keeps the newest entry in view at the bottom.
      ScrollViewReader { proxy in
        List(log.entries) { entry in
          Text(
            "\(entry.sequence) \(entry.time.formatted(date: .omitted, time: .standard)) \(entry.text)",
          )
          .vaStyle(.monoMeta)
        }
        .onChange(of: log.entries.last?.id) { _, newID in
          if let newID {
            proxy.scrollTo(newID, anchor: .bottom)
          }
        }
      }
    }
  }

  private var promptSection: some View {
    VStack(alignment: .leading) {
      Text("Prompt")
        .vaStyle(.heading)
        .padding(.top)
      ScrollView {
        Text(prompt.isEmpty ? "—" : prompt)
          .frame(maxWidth: .infinity, alignment: .leading)
          .textSelection(.enabled)
      }
    }
    .padding(.horizontal)
  }

  /// Opens the training wizard, which records wake-word samples. Needs the mic
  /// on.
  private var samplesSection: some View {
    Section("Wake Word") {
      Button("Train IaPapo") {
        // The wizard opens INACTIVE, so only check that IDLE would be allowed.
        // A blocked entry enters IDLE to show its own sheet or alert instead,
        // and the wizard stays closed so the two sheets do not collide.
        let availability = voiceService.availability
        if entryBlock(for: .idle, availability: availability) == nil {
          showWizard = true
        } else {
          onSelect(.idle)
        }
      }
    }
  }

  private var stateSection: some View {
    Section("State") {
      LabeledContent("Audio Session") {
        // Red on any failure or interruption. Green when the app's session is
        // active (playAndRecord).
        // Gray for the soloAmbient default.
        Text(session.category)
          .foregroundStyle(session.isBad ? .red : session
            .isPlayAndRecord ? .green : .gray)
      }
      LabeledContent("Microphone Permission") {
        Text(session.micPermission)
          .foregroundStyle(micPermissionColor)
      }
      LabeledContent("Speech Permission", value: session.speechPermission)
      LabeledContent("Speech Model (\(speech.locale.identifier))") {
        Text(speech.modelStatus)
          .foregroundStyle(speechModelColor)
      }
      Picker(
        "ChatState",
        selection: Binding(get: { chatState }, set: onSelect),
      ) {
        ForEach(Self.states, id: \.self) { state in
          Text(String(describing: state)).tag(state)
        }
      }
      .pickerStyle(.menu)
      LabeledContent("Audio Input") {
        VStack(alignment: .trailing) {
          Text("\(session.inputName): \(microphone.isOn ? "ON" : "OFF")")
            .foregroundStyle(micColor)
          // Bar spans −60 dBFS (empty) to 0 dBFS (full).
          ProgressView(value: min(max((microphone.level + 60) / 60, 0), 1))
            .frame(width: 160)
          Text(microphone
            .isOn ? String(format: "%.0f dBFS", microphone.level) : "—")
            .vaStyle(.monoMeta)
        }
      }
      LabeledContent("Audio Output") {
        // Shows the cue while it plays, then fades back to OFF when it ends.
        Text(
          "\(session.outputName): \(cues.nowPlaying.map { String(describing: $0) } ?? "OFF")",
        )
        .foregroundStyle(cues.nowPlaying == nil ? .gray : .green)
        .contentTransition(.opacity)
        .animation(.easeOut(duration: 0.6), value: cues.nowPlaying)
      }
      LabeledContent(
        "Last cue",
        value: cues.lastCue.map { String(describing: $0) } ?? "—",
      )
    }
  }
}

#Preview {
  ContentView()
}
