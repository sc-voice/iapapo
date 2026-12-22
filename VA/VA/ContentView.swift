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

/// Root view with a Home tab and a Developer tab.
struct ContentView: View {
  /// The app's one conversation state, owned by the global voice agent.
  private var chatState: VAState { voiceAgent.state }
  /// Whether the mic and speech model can be used right now.
  private var availability: Availability {
    Availability(microphone: !microphone.isDenied, speech: speech.availability)
  }

  @State private var log: EventLog
  @State private var cues: CuePlayer
  @State private var session: AudioSessionModel
  @State private var microphone: Microphone
  @State private var speech: SpeechModel
  @State private var recorder: ClipRecorder
  @State private var wakeScores: WakeScoreModel
  @State private var wake: WakeFeed
  @State private var speaker: Speaker
  /// The folder for the current recording session, created on the first sample.
  @State private var take: URL?
  /// The clip being written between `beginClip` and `endClip`, if any.
  @State private var openClip: URL?
  /// The reason the last entry was refused, shown in the alert until dismissed.
  @State private var block: EntryBlock?
  /// Shows the speech model download sheet when entry is refused only for a
  /// missing model.
  @State private var showDownload = false
  /// Shown at launch when there are no providers and Apple Intelligence is not
  /// active.
  @State private var showAppleAlert = false
  /// The state the user tried to enter, retried once the model is installed.
  @State private var pendingState: VAState?
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(UserDefaultsSettings
    .enableWakeWordKey) private var enableWakeWord = false

  init() {
    let log = appLog
    let session = AudioSessionModel(log: log)
    let speech = SpeechModel(log: log)
    let microphone = Microphone(log: log, session: session)
    let recorder = ClipRecorder(log: log)
    let wakeScores = WakeScoreModel()
    let cues = voiceCues
    let speaker = voiceSpeaker
    let agent = voiceAgent
    wakeScores.onAboveAmbient = { agent.heard() }
    agent.send(VAEvent(action: .set, noun: .micAvailable,
                       value: microphone.isDenied ? "false" : "true"))
    let wake = WakeFeed(
      model: wakeScores,
      log: log,
      agent: agent,
      settings: appSettings,
    )
    // Every captured buffer goes to the analyzer, the sample recorder and the
    // wake scorer. Each drops it when idle.
    microphone.onBuffer = { [weak microphone] buffer in
      speech.feed(buffer)
      recorder.capture(buffer)
      wake.feed(buffer)
      wakeScores.ringDb = microphone?.level ?? -160
    }
    _log = State(initialValue: log)
    _cues = State(initialValue: cues)
    _session = State(initialValue: session)
    _speech = State(initialValue: speech)
    _microphone = State(initialValue: microphone)
    _recorder = State(initialValue: recorder)
    _wakeScores = State(initialValue: wakeScores)
    _wake = State(initialValue: wake)
    _speaker = State(initialValue: speaker)
  }

  /// Arms the recorder for one clip of `label` in the current take. The clip
  /// stays open until `endClip`.
  /// Audio is captured only once the mic is running, so an entry cue played
  /// before that is not recorded.
  private func beginClip(_ label: SampleLabel) async -> Bool {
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
      await cues.untilSilent()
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
  private func endClip(keep: Bool) -> Bool {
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

  /// Moves to a state picked from the icon bar. Inactive goes through the mic
  /// button's path so the agent is disabled too.
  private func select(_ target: VAState) {
    if target == .inactive {
      toggleAgent()
    } else {
      enter(target)
    }
  }

  /// Disables or enables the voice agent, then enters the matching state so the
  /// mic and cues follow. Enabling is skipped when entry is refused, so the
  /// agent
  /// stays inactive.
  private func toggleAgent() {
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
  /// session changes and
  /// starts after, so the category change never happens while capture is
  /// running. Then performs the cues.
  private func enter(_ state: VAState) {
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
        block = refused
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
      await cues.untilSilent()
      // Skip if the chat has moved on while the cue played.
      guard chatState == step.state else { return }
      microphone.start()
      if step.state == .listening { speech.start() }
      // The wake word needs the mic, so it stays off when the mic is denied or
      // the
      // setting is off.
      if enableWakeWord, !microphone.isDenied { wake.start() }
    }
  }

  var body: some View {
    TabView {
      Tab("Home", systemImage: "house") {
        BackgroundWrapper {
          HomeView(
            state: chatState,
            microphone: microphone,
            speech: speech,
            wakeScores: wakeScores,
            onMicTap: toggleAgent,
            onSelect: select,
          )
          // The prompt is at the top, so the keyboard should not move the Home
          // layout.
          .ignoresSafeArea(.keyboard)
        }
      }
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
            onSelect: enter,
            onBeginClip: beginClip,
            onEndClip: endClip,
          )
        }
      }
      Tab("Model", systemImage: "rectangle.stack") {
        BackgroundWrapper(blur: tabBackgroundBlur) {
          ModelView()
        }
      }
      Tab("Settings", systemImage: "gear") {
        BackgroundWrapper(blur: tabBackgroundBlur) {
          SettingsView()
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
    .onChange(of: scenePhase) { _, phase in
      // Permission can change in Settings while the app is away, so re-read on
      // return.
      if phase == ScenePhase.active {
        session.refresh()
      }
    }
    .alert(
      block.map(blockTitle) ?? "",
      isPresented: Binding(
        get: { block != nil },
        set: { if !$0 { block = nil } },
      ),
    ) {
      Button("OK") {}
    } message: {
      Text(block.map(blockMessage) ?? "")
    }
    .sheet(isPresented: $showDownload) {
      SpeechDownloadView(
        speech: speech,
        message: blockMessage(.speechModelNotInstalled),
      ) {
        showDownload = false
        if let target = pendingState {
          pendingState = nil
          enter(target)
        }
      }
    }
  }
}

/// Shows the agent name as a large title, with the microphone button and the
/// agent view under it.
struct HomeView: View {
  let state: VAState
  let microphone: Microphone
  let speech: SpeechModel
  let wakeScores: WakeScoreModel
  let onMicTap: () -> Void
  let onSelect: (VAState) -> Void
  /// Whether the arrow and icon bar are visible.
  @State private var barShown = true
  /// Whether the pointer is over the mic button while the agent is inactive.
  /// The
  /// bar then shows the one state the user can enter: idle.
  @State private var barHovered = false
  /// The 10-second countdown that hides the icon bar. Any show restarts it.
  @State private var iconbarCountdown: Task<Void, Never>?
  /// The state a bar tap asked for. Its state change does not show the bar
  /// again.
  @State private var tappedTarget: VAState?
  /// Whether accessibility focus is inside the icon bar. Focus keeps the bar
  /// open.
  @AccessibilityFocusState private var barFocused: Bool
  /// The icon button that holds accessibility focus, if any.
  @AccessibilityFocusState private var focusedIcon: VAState?
  /// Keyboard focus: whether the prompt field holds it.
  @FocusState private var promptFocused: Bool
  /// Keyboard focus: the icon button that holds it, if any.
  @FocusState private var keyboardIcon: VAState?
  /// The prompt the user types. Owned by the user.
  @State private var promptEntry = ""
  /// The prompt's insertion point, moved to the end when speech is appended.
  @State private var promptSelection: TextSelection?
  /// The wait before pending speech moves into `promptEntry`. Restarted by each
  /// user edit and each new commit.
  @State private var moveTask: Task<Void, Never>?
  /// How long the prompt stays unchanged before pending speech moves in.
  static let promptIdleTime = Duration.milliseconds(500)
  /// The turn shown above the prompt. A new submit replaces it.
  @State private var currentTurn: ChatTurn?
  /// The section the user is watching in the turn's tab view. Updates propagate
  /// from the shadow to the observed turn only when this tab is selected.
  @State private var observedSection: ChatTurnView.Section = .reply
  /// The shadow turn the stream accumulates in. Copied section-by-section as
  /// the user switches tabs, and in full at turn end. Nil when no turn is in flight.
  @State private var shadowTurn: ChatTurn?
  /// The default provider, as chosen in Settings. Its default model is on the
  /// provider.
  @AppStorage(LLMProviderStore
    .defaultProviderKey) private var defaultProviderID = ""
  /// The provider that writes the turn summary, as chosen in Settings.
  @AppStorage(LLMProviderStore
    .summaryProviderKey) private var summaryProviderID = LLMProvider
      .appleFoundationModels.id
  /// Whether a new turn summary is spoken aloud, as chosen in Settings.
  @AppStorage(UserDefaultsSettings.speakSummaryKey) private var speakSummary =
    true
  @AppStorage(UserDefaultsSettings.showMicLevelKey) private var showMicLevel =
    false
  @Environment(\.openURL) private var openURL
  /// True when the last reply failed because Apple's on-device model is off, so
  /// the Settings button shows.
  @State private var offerSettings = false
  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0

  /// Sends the prompt to the default provider and model as a new turn,
  /// replacing
  /// `currentTurn`. The reply arrives in one piece; errors show as the reply.
  private func submitPrompt() {
    let text = promptEntry.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    VALogger.resetElapsed()
    VALogger.log.info("prompt submitted: \(text)")
    #if canImport(UIKit)
    VALogger.log.info("text size: \(UIApplication.shared.preferredContentSizeCategory.rawValue) body=\(TextMetrics.bodyPointSize)pt")
    #endif
    // The observed turn is what the view shows. Its content does not change
    // until the turn ends: it shows the prompt and thinking placeholders, then
    // the shadow's content is copied into it in one step.
    let turn = ChatTurn(userPrompt: text)
    currentTurn = turn
    offerSettings = false
    promptEntry = ""
    turn.beginThinking()
    // The agent thinks while the reply is pending, then returns to the state it
    // was in.
    let previous = state
    voiceAgent.send(VAEvent(
      action: .set,
      noun: .voiceAgentState,
      value: VAState.thinking.rawValue,
    ))
    let providers = LLMProviderStore.load()
    guard let provider = providers
      .first(where: { $0.id == defaultProviderID }) ?? providers.first
    else {
      turn.updateReply("Error: no LLM provider is configured.")
      turn.finish()
      restoreAgentState(previous)
      return
    }
    // The shadow accumulates the stream. It is unobserved by the view, so the
    // tab view stays stable while the reply and thought stream in.
    let shadow = ChatTurn(userPrompt: text)
    shadowTurn = shadow
    // A separate summary provider also gets the prompt, when it differs from
    // the default.
    if let summaryProvider = providers
      .first(where: { $0.id == summaryProviderID }),
      summaryProvider.id != provider.id
    {
      submitSummary(text, to: summaryProvider, for: shadow, observed: turn)
    }
    let model = provider.resolvedDefaultModel
    let sectionBinding = $observedSection
    Task {
      var loggedThoughtDelta = false
      var loggedReplyDelta = false
      do {
        let stream = try await provider.chatStream(
          [
            LLMMessage(role: .system, content: LLMModelDefaults.inferenceSystemPrompt()),
            LLMMessage(role: .user, content: text),
          ],
          model: model,
        )
        for try await event in stream {
          switch event {
          case let .reasoning(delta):
            shadow.appendThought(delta)
            if sectionBinding.wrappedValue == .thought { turn.appendThought(delta) }
            if !loggedThoughtDelta {
              VALogger.log.debug("thought delta (\(delta.count) chars) shadow=\(shadow.agentThought.count) observed=\(turn.agentThought.count)")
              loggedThoughtDelta = true
            }
          case let .text(delta):
            shadow.appendReply(delta)
            if sectionBinding.wrappedValue == .reply { turn.appendReply(delta) }
            if !loggedReplyDelta {
              VALogger.log.debug("reply delta (\(delta.count) chars) shadow=\(shadow.agentResponse.count) observed=\(turn.agentResponse.count)")
              loggedReplyDelta = true
            }
          case let .done(finishReason):
            VALogger.log.info("stream done (finishReason: \(finishReason))")
            if finishReason == "length" {
              shadow.markTruncated()
              if sectionBinding.wrappedValue == .reply { turn.markTruncated() }
            }
          }
        }
      } catch {
        let error = "Error: \(error.localizedDescription)"
        shadow.updateReply(error)
        if sectionBinding.wrappedValue == .reply { turn.updateReply(error) }
        if case .appleModelUnavailable? = error as? LLMClientError {
          offerSettings = true
        }
      }
      shadow.finish()
      turn.copyFrom(shadow)
      shadowTurn = nil
      VALogger.log.info("turn copied to observed turn (reply \(turn.agentResponse.count) chars, thought \(turn.agentThought.count) chars, summary: \(turn.agentSummary == nil ? "nil" : "present"))")
      restoreAgentState(previous)
    }
  }

  /// Copies the shadow turn's section for `section` into the observed turn, so
  /// a tab the user just switched to shows the accumulated content.
  /// - Parameter section: the tab now in view.
  private func copyShadowSection(_ section: ChatTurnView.Section) {
    guard let shadow = shadowTurn, let turn = currentTurn else { return }
    VALogger.log.debug("copying shadow section: \(section)")
    switch section {
    case .you:
      break
    case .summary:
      if let summary = shadow.agentSummary { turn.updateSummary(summary) }
    case .thought:
      turn.setThought(shadow.agentThought)
    case .reply:
      turn.updateReply(shadow.agentResponse)
      if shadow.truncated { turn.markTruncated() }
    }
  }

  /// Sends the prompt to the summary provider. Its reply becomes the turn's
  /// summary,
  /// and is spoken when Speak Summary is on. Errors show as the summary.
  /// - Parameters:
  ///   - text: the prompt to summarize.
  ///   - provider: the summary provider.
  ///   - turn: the turn whose summary is set.
  private func submitSummary(
    _ text: String,
    to provider: LLMProvider,
    for turn: ChatTurn,
    observed: ChatTurn,
  ) {
    let model = provider.resolvedDefaultModel
    let sectionBinding = $observedSection
    Task {
      var loggedThoughtDelta = false
      var loggedReplyDelta = false
      do {
        let summary = try await provider.send(text, model: model)
        VALogger.log.info("summary arrived (\(summary.count) chars)")
        turn.updateSummary(summary)
        if sectionBinding.wrappedValue == .summary { observed.updateSummary(summary) }
        if speakSummary { speakSummaryNow(summary) }
      } catch {
        let error = "Error: \(error.localizedDescription)"
        turn.updateSummary(error)
        if sectionBinding.wrappedValue == .summary { observed.updateSummary(error) }
      }
    }
  }

  /// Speaks a summary as soon as it arrives. The agent is `.speaking` while it
  /// plays,
  /// then returns to the state it was in.
  /// - Parameter summary: the text to speak.
  private func speakSummaryNow(_ summary: String) {
    let previous = state
    voiceAgent.send(VAEvent(
      action: .set,
      noun: .voiceAgentState,
      value: VAState.speaking.rawValue,
    ))
    voiceSpeaker.say(summary) {
      restoreAgentState(previous)
    }
  }

  /// Sends the agent back to `state` after a reply finishes.
  private func restoreAgentState(_ state: VAState) {
    voiceAgent.send(VAEvent(
      action: .set,
      noun: .voiceAgentState,
      value: state.rawValue,
    ))
  }

  /// How long the icon bar stays visible after the last show, in seconds.
  static let iconbarTimeout = Duration.seconds(2)

  /// Shows the icon bar and restarts the countdown. When the countdown ends,
  /// the
  /// bar hides.
  private func showBar() {
    iconbarCountdown?.cancel()
    withAnimation(.easeIn(duration: 0.3)) { barShown = true }
    iconbarCountdown = Task {
      try? await Task.sleep(for: Self.iconbarTimeout)
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.5)) { barShown = false }
      barHovered = false
    }
  }

  /// Moves accessibility focus to the first icon button after a mic tap. Waits
  /// briefly so the bar has appeared first.
  private func focusFirstIcon() {
    // A tap from inactive goes to idle, so the bar will show idle's icons.
    let from: VAState = state == .inactive ? .idle : state
    guard let first = AgentView.permittedNext(
      from: from,
      micAvailable: !microphone.isDenied,
    ).first else { return }
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      // Leaving the prompt dismisses the keyboard; focus moves to the first
      // icon.
      promptFocused = false
      keyboardIcon = first
      focusedIcon = first
    }
  }

  /// Restarts the wait, then moves pending speech into `promptEntry` if it is
  /// still pending.
  private func scheduleMove() {
    moveTask?.cancel()
    moveTask = Task {
      try? await Task.sleep(for: Self.promptIdleTime)
      guard !Task.isCancelled else { return }
      let text = speech.takePending()
      guard !text.isEmpty else { return }
      let joined = promptEntry.isEmpty ? text : promptEntry + "\n" + text
      promptEntry = joined
      // Move the insertion point to the new end, so the field scrolls to it.
      promptSelection = TextSelection(insertionPoint: joined.endIndex)
    }
  }

  /// Hides the icon bar at once and cancels the countdown. Used when a bar
  /// button
  /// is tapped.
  private func hideBar() {
    iconbarCountdown?.cancel()
    withAnimation(.easeOut(duration: 0.5)) { barShown = false }
    barHovered = false
  }

  var body: some View {
    VStack(spacing: 32) {
      // The parrot and title show only while the agent is inactive.
      if state == .inactive {
        Image("stochastic-parrot")
          .resizable()
          .scaledToFit()
          .frame(width: 100, height: 100)
          .padding(.bottom, -20)
          .accessibilityHidden(true)
        Text(VAConfig().agentName)
          .vaStyle(.icon(72), weight: .bold)
          .minimumScaleFactor(0.5)
      }
      HStack(spacing: 0) {
        Image(systemName: "bubble.and.pencil")
          .vaStyle(.title)
          .opacity(speech.isRunning ? 1 : 0.25)
          .accessibilityHidden(true)
        AgentStateButton(
          state: state,
          micOn: microphone.isOn,
          level: microphone.level,
          denied: microphone.isDenied,
          waiting: (state != .inactive && !microphone.isOn)
            || speech.modelStatus == "downloading",
          action: {
            showBar()
            if state == .inactive { onMicTap() }
            focusFirstIcon()
          },
          ringOpen: wakeScores
            .windowAboveAmbient(by: appSettings.ambientWakeDb),
          showRing: showMicLevel,
          damping: 0.3,
        )
        // Hovering the mic button always shows the icon bar.
        .onHover { hovering in
          guard hovering else { return }
          if state == .inactive { barHovered = true }
          showBar()
        }
        // The gap sits inside the bar, so a hidden bar adds no width and the
        // button stays centered.
        // Faded-out bars leave the layout, so the button recenters.
        if barShown, state != .inactive || barHovered {
          HStack(spacing: 0) {
            Image(systemName: "arrow.right")
              .vaStyle(.title)
              .foregroundStyle(.blue)
            AgentView(
              state: state,
              micAvailable: !microphone.isDenied,
              focusedIcon: $focusedIcon,
              keyboardIcon: $keyboardIcon,
              onSelect: { target in
                tappedTarget = target
                hideBar()
                onSelect(target)
              },
            )
          }
          .padding(.leading, 24)
          .transition(.opacity)
          .accessibilityFocused($barFocused)
          // While the pointer is over the bar, the countdown is paused. It
          // restarts
          // at the full timeout when the pointer leaves.
          .onHover { hovering in
            if hovering {
              iconbarCountdown?.cancel()
            } else {
              showBar()
            }
          }
        }
      }
      .animation(.easeInOut(duration: 0.3), value: state != .inactive)
      // The prompt area is shown only while the agent is active.
      if state != .inactive {
        VStack(spacing: 8) {
          // The latest turn, shown above the prompt.
          // User area: the prompt, typed or moved in from speech. It stays
          // above the turn.
          HStack(alignment: .center, spacing: 0) {
            Button {
              promptEntry = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.primary, Color(.systemBackground))
                .vaStyle(.title)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(promptEntry.isEmpty)
            .accessibilityLabel("Clear prompt")
            TextField(
              "Prompt",
              text: $promptEntry,
              selection: $promptSelection,
              axis: .vertical,
            )
            .lineLimit(3 ... 15)
            .textFieldStyle(.roundedBorder)
            .vaStyle(.subtitle)
            .focused($promptFocused)
            // A second Enter on an empty line (text ending in two newlines)
            // submits.
            .onChange(of: promptEntry) { _, new in
              // A line that is only "submit" (from speech or typing) is removed
              // and submits the rest.
              var lines = new.components(separatedBy: "\n")
              if let index = lines.firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces)
                  .caseInsensitiveCompare("submit") == .orderedSame
              }) {
                lines.remove(at: index)
                promptEntry = lines.joined(separator: "\n")
                submitPrompt()
                return
              }
              guard new.hasSuffix("\n\n") else { return }
              promptEntry = String(new.dropLast(2))
              submitPrompt()
            }
          }
          // The latest turn, shown below the prompt.
          if let currentTurn {
            ChatTurnView(turn: currentTurn, section: $observedSection)
              .onChange(of: observedSection) { _, new in
                VALogger.log.info("tab switched to \(new)")
                copyShadowSection(new)
              }
          }
          if offerSettings {
            Button("Open Settings") {
              // Opens this app's page in Settings (same as
              // UIApplication.openSettingsURLString).
              if let url = URL(string: "app-settings:") {
                openURL(url)
              }
            }
            .buttonStyle(.borderedProminent)
          }
          // Agent area: finalized speech, waiting to move into the prompt.
          Text(speech.pending)
            .vaStyle(.subtitle)
            .foregroundStyle(.blue)
          // Apple area: the phrase still being recognized.
          Text(speech.volatile)
            .vaStyle(.subtitle)
            .foregroundStyle(Color.gray.opacity(0.5))
        }
        // The column widens with zoom, up to the detail view's width.
        .frame(maxWidth: TextMetrics.zoomed(540, zoom))
      }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .onAppear { showBar() }
    // Focus inside the bar holds it open: cancel the hide countdown. Leaving
    // the
    // bar restarts the countdown.
    .onChange(of: barFocused) { _, focused in
      showBar()
      if focused { iconbarCountdown?.cancel() }
    }
    .onChange(of: promptEntry) { _, _ in scheduleMove() }
    .onChange(of: speech.pending) { _, _ in scheduleMove() }
    .onChange(of: state) { _, new in
      // Idle is keyboard-first: the prompt takes focus.
      if new == .idle { promptFocused = true }
      // A bar tap already hid the bar; its state change must not show it again.
      if new == tappedTarget {
        tappedTarget = nil
        return
      }
      showBar()
    }
  }
}

/// The microphone button that turns the voice agent on and off. The ring shows
/// the mic level while the mic is on. A spinner replaces the icon while
/// waiting.
/// When permission is denied the button is disabled and shows a red outline.
struct AgentStateButton: View {
  /// The current agent state. The icon follows it while active.
  let state: VAState
  /// Whether the microphone is capturing.
  let micOn: Bool
  /// Microphone level in dBFS.
  let level: Float
  /// Whether microphone permission is denied.
  let denied: Bool
  /// Whether the button must wait, such as while the mic starts or a speech
  /// model downloads.
  let waiting: Bool
  /// Called when the user taps the button.
  let action: () -> Void
  /// Whether the window level is above the ambient floor by the gate margin.
  /// Only
  /// idle uses it: the ring is green when true and gray otherwise.
  let ringOpen: Bool
  /// Whether the mic level ring is drawn. The icon color follows the level
  /// either way.
  let showRing: Bool
  /// The fraction of the gap to each new mic level closed per update (about
  /// every
  /// 0.1 s). 1 means no damping.
  var damping: Float = 1
  /// The damped level the ring shows.
  @State private var smoothed: Float = -160
  @AppStorage(UserDefaultsSettings
    .enableWakeWordKey) private var enableWakeWord = false

  /// The level color by dB above the ambient level. Below ambient it is the
  /// foreground. Ambient to +6 dB mixes the foreground toward blue (0 to 0.5);
  /// +6 to +12 mixes it toward green (0.5 to 1). +12 to +24 mixes green toward
  /// yellow, +24 to +36 yellow toward red, and above +36 is red.
  private var levelColor: Color {
    let db = Double(smoothed - WakeMonitor.ambientSilenceDb)
    switch db {
    case ..<6:
      return Color.primary.mix(with: .blue, by: min(max(db, 0), 6) / 6 * 0.5)
    case ..<12:
      return Color.primary.mix(with: .green, by: 0.5 + (db - 6) / 6 * 0.5)
    case ..<24:
      return Color.green.mix(with: .yellow, by: (db - 12) / 12)
    default:
      return Color.yellow.mix(with: .red, by: min((db - 24) / 12, 1))
    }
  }

  /// The symbol at `tick`: the moon when inactive, a red ladybug slash when
  /// idle
  /// without the mic, a keyboard when listening without the mic (typing
  /// replaces
  /// speech), and the current state's symbol otherwise.
  /// - Parameter tick: the whole second, passed to `AgentView.symbol`.
  private func icon(tick: Int) -> String {
    if state == .inactive { return "moon.zzz" }
    if denied, state == .idle { return "ladybug.slash" }
    if denied, state == .listening { return "keyboard" }
    return AgentView.symbol(for: state, tick: tick)
  }

  var body: some View {
    Button(action: action) {
      TimelineView(.animation) { context in
        let seconds = context.date.timeIntervalSinceReferenceDate
        let tick = Int(seconds)
        ZStack {
          // Inactive shows no ring; the setting hides it otherwise.
          if state != .inactive, showRing {
            LevelRing(
              // Idle shows the level only while the window rule holds.
              value: micOn && (state != .idle || ringOpen)
                ?
                Double((smoothed - WakeMonitor.ambientSilenceDb) /
                  -WakeMonitor.ambientSilenceDb)
                : 0,
              fill: state == .idle && !ringOpen ? .gray : .green,
            )
          }
          if waiting, !denied {
            ProgressView()
          } else {
            Image(systemName: icon(tick: tick))
              .vaStyle(.title)
              .foregroundStyle(
                denied && state == .idle ? .red
                  : state == .inactive || denied ||
                  (state == .idle && !enableWakeWord) ? .primary
                  : levelColor,
              )
          }
        }
      }
    }
    .buttonStyle(.plain)
    .disabled(waiting)
    .onChange(of: level) { _, new in
      smoothed += damping * (new - smoothed)
    }
  }
}

/// A bar of icons for the states the user can move to next. Tapping one enters
/// that state. Paired symbols flip every second with a fade.
struct AgentView: View {
  let state: VAState
  /// Whether the mic can be used. When it cannot, listening is typed, so its
  /// icon is a keyboard.
  let micAvailable: Bool
  /// Accessibility focus for the icon buttons, keyed by the state each enters.
  let focusedIcon: AccessibilityFocusState<VAState?>.Binding
  /// Keyboard focus for the icon buttons, keyed by the state each enters.
  let keyboardIcon: FocusState<VAState?>.Binding
  /// Called with the state the user taps.
  let onSelect: (VAState) -> Void

  /// The states the icon bar offers from `state`: the transition table's
  /// reachable
  /// states, minus thinking (entered by speech, not supported yet). Without the
  /// mic, idle is never offered, since the user types.
  /// - Parameters:
  ///   - state: the current state.
  ///   - micAvailable: whether the mic can be used.
  static func permittedNext(from state: VAState,
                            micAvailable: Bool) -> [VAState]
  {
    let targets = reachable(from: state).filter { $0 != .thinking }
    if micAvailable { return targets }
    return targets.filter { $0 != .idle }
  }

  /// The icon the pointer is over, if any. Its icon turns blue.
  @State private var hoveredIcon: VAState?

  var body: some View {
    TimelineView(.animation) { context in
      let seconds = context.date.timeIntervalSinceReferenceDate
      let tick = Int(seconds)
      // One full turn every 4 seconds.
      let spin = Angle
        .degrees(seconds.truncatingRemainder(dividingBy: 4) / 4 * 360)
      HStack(spacing: 8) {
        ForEach(
          Self.permittedNext(from: state, micAvailable: micAvailable),
          id: \.self,
        ) { icon in
          Button {
            onSelect(icon)
          } label: {
            Image(systemName: Self.barSymbol(
              for: icon,
              tick: tick,
              micAvailable: micAvailable,
            ))
            .vaStyle(.title)
            .contentTransition(.opacity)
            .rotationEffect(icon == .thinking ? spin : .zero)
            .foregroundStyle(hoveredIcon == icon ? Color.blue : Color.primary)
          }
          .buttonStyle(.plain)
          .onHover { hovering in
            hoveredIcon = hovering ? icon : nil
          }
          .accessibilityFocused(focusedIcon, equals: icon)
          .focused(keyboardIcon, equals: icon)
        }
      }
      .animation(.easeInOut(duration: 0.5), value: tick)
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
    }
  }

  /// The idle icon color at `seconds`. Fades to green over 2 seconds, holds 2
  /// seconds, and fades back over 2 seconds, repeating every 6 seconds.
  /// - Parameter seconds: time since the reference date.
  static func idleColor(at seconds: Double) -> Color {
    let phase = seconds.truncatingRemainder(dividingBy: 6)
    let breathe = phase < 2 ? phase / 2 : phase < 4 ? 1 : (6 - phase) / 2
    return Color(.systemBackground).mix(with: .green, by: breathe)
  }

  /// The symbol for one icon-bar button. Without the mic, inactive shows a moon
  /// and listening shows a keyboard, since the user types.
  /// - Parameters:
  ///   - state: the state the button enters.
  ///   - tick: the whole second, passed to `symbol(for:tick:)`.
  ///   - micAvailable: whether the mic can be used.
  static func barSymbol(for state: VAState, tick: Int,
                        micAvailable: Bool) -> String
  {
    if micAvailable { return symbol(for: state, tick: tick) }
    switch state {
    case .inactive: return "moon.zzz"
    case .listening: return "keyboard"
    default: return symbol(for: state, tick: tick)
    }
  }

  /// The SF Symbol for `state`. Paired symbols alternate on each tick.
  /// - Parameters:
  ///   - state: the state to draw.
  ///   - tick: the whole second, used to pick the filled or outline variant.
  static func symbol(for state: VAState, tick: Int) -> String {
    let filled = (tick / 2).isMultiple(of: 2)
    switch state {
    case .inactive: return "moon.zzz"
    case .idle: return "keyboard"
    case .listening: return "ear"
    case .thinking: return filled ? "puzzlepiece.extension.fill" : "puzzlepiece.extension"
    case .speaking: return filled ? "character.bubble" : "bubble"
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
        let availability = Availability(
          microphone: !microphone.isDenied,
          speech: speech.availability,
        )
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
