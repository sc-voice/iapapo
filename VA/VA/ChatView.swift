//
//  ChatView.swift
//  VA
//

import SwiftUI
import VACore
/// Shows the agent name as a large title, with the microphone button and the
/// agent view under it.
struct ChatView: View {
  /// The outline leaf that routes to this screen. Pinned by the app-ux-tree
  /// ingestion.
  static let viewZUID = try! ZUID.fromString("07XylihHTJwASUvaJvijPv")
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
  @AppStorage(UserDefaultsSettings.showMicLevelKey) private var showMicLevel =
    false
  @Environment(\.openURL) private var openURL
  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0

  /// The prompt field bindings. `activeChat` is a global, so the `$` projection
  /// does not apply; these are the bindings SwiftUI wants.
  private var promptEntry: Binding<String> {
    Binding(
      get: { activeChat.promptEntry },
      set: { activeChat.promptEntry = $0 }
    )
  }

  private var promptSelection: Binding<TextSelection?> {
    Binding(
      get: { activeChat.promptSelection },
      set: { activeChat.promptSelection = $0 }
    )
  }

  private var observedSection: Binding<ChatTurnView.Section> {
    Binding(
      get: { activeChat.observedSection },
      set: { activeChat.observedSection = $0 }
    )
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
              activeChat.promptEntry = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.primary, Color(.systemBackground))
                .vaStyle(.title)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(activeChat.promptEntry.isEmpty)
            .accessibilityLabel("Clear prompt")
            TextField(
              "Prompt",
              text: promptEntry,
              selection: promptSelection,
              axis: .vertical,
            )
            .lineLimit(3 ... 15)
            .textFieldStyle(.roundedBorder)
            .vaStyle(.subtitle)
            .focused($promptFocused)
            // A second Enter on an empty line (text ending in two newlines)
            // submits.
            .onChange(of: activeChat.promptEntry) { _, new in
              // A line that is only "submit" (from speech or typing) is removed
              // and submits the rest.
              var lines = new.components(separatedBy: "\n")
              if let index = lines.firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces)
                  .caseInsensitiveCompare("submit") == .orderedSame
              }) {
                lines.remove(at: index)
                activeChat.promptEntry = lines.joined(separator: "\n")
                activeChat.submitPrompt()
                return
              }
              guard new.hasSuffix("\n\n") else { return }
              activeChat.promptEntry = String(new.dropLast(2))
              activeChat.submitPrompt()
            }
          }
          // The latest turn, shown below the prompt.
          if let currentTurn = activeChat.currentTurn {
            ChatTurnView(turn: currentTurn, section: observedSection)
              .onChange(of: activeChat.observedSection) { _, new in
                VALogger.log.info("tab switched to \(new)")
                activeChat.copyShadowSection(new)
              }
          }
          if activeChat.offerSettings {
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
    .onChange(of: activeChat.promptEntry) { _, _ in activeChat.scheduleMove() }
    .onChange(of: speech.pending) { _, _ in activeChat.scheduleMove() }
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

/// The chat screen as the detail pane shows it: background, chat view, keyboard
/// behavior.
struct ChatScreen: View {
  var body: some View {
    BackgroundWrapper {
      ChatView(
        state: voiceAgent.state,
        microphone: voiceService.microphone,
        speech: voiceService.speech,
        wakeScores: voiceService.wakeScores,
        onMicTap: { voiceService.toggleAgent() },
        onSelect: { voiceService.select($0) },
      )
      // The prompt is at the top, so the keyboard should not move the chat
      // layout.
      .ignoresSafeArea(.keyboard)
    }
  }
}
