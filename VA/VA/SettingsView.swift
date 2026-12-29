import AVFoundation
import SwiftUI
import VACore

/// Speaks a short sample in a chosen voice so the user can audition it.
@MainActor
final class VoicePreviewer {
  private let synthesizer = AVSpeechSynthesizer()

  /// Speaks "This is VOICE. The time is TIME." in `voice`, replacing any sample
  /// in progress.
  func play(_ voice: AVSpeechSynthesisVoice) {
    let time = DateFormatter.localizedString(
      from: Date(), dateStyle: .none, timeStyle: .short,
    )
    let utterance = AVSpeechUtterance(
      string: "This is \(voice.name). The time is \(time).")
    utterance.voice = voice
    synthesizer.stopSpeaking(at: .immediate)
    synthesizer.speak(utterance)
  }
}

/// Vertical spacing inside each accordion section, shared so the sections line
/// up.
private let vstackSpacing: CGFloat = 8
private let vstackLPadding: CGFloat = 2

/// The accordion sections in the Settings dialog. At most one is open at a
/// time.
enum SettingsSection: Hashable {
  case providers
  case listening
  case speaking
  case snapshot
  case other
}

/// Settings screen: voice selection grouped by quality, with a preview button
/// per voice.
struct SettingsView: View {
  /// The outline leaf that routes to this screen. Pinned by the app-ux-tree
  /// ingestion.
  static let viewZUID = try! ZUID.fromString("07XylQffsJeBfQRHQuz9jI")
  @AppStorage(UserDefaultsSettings.voiceIdentifierKey) private var voiceID = ""
  @AppStorage(UserDefaultsSettings.ambientWakeDbKey) private var ambientWakeDb =
    UserDefaultsSettings.defaultAmbientWakeDb
  @AppStorage(UserDefaultsSettings.listenTimeoutKey) private var listenTimeout =
    UserDefaultsSettings.defaultListenTimeout
  @AppStorage(UserDefaultsSettings.showMicLevelKey) private var showMicLevel =
    false
  @AppStorage(UserDefaultsSettings
    .enableWakeWordKey) private var enableWakeWord = false
  @State private var previewer = VoicePreviewer()
  @AppStorage(LLMProviderStore
    .defaultProviderKey) private var defaultProviderID = ""
  /// The provider that writes summaries. Defaults to Apple Foundation Models.
  @AppStorage(LLMProviderStore
    .summaryProviderKey) private var summaryProviderID = LLMProvider
      .appleFoundationModels.id
  @AppStorage(UserDefaultsSettings.speakSummaryKey) private var speakSummary =
    true
  /// The label that marks the outline's home node. Blank means the default.
  @AppStorage(UserDefaultsSettings.homeLabelKey) private var homeLabel =
    UserDefaultsSettings.defaultHomeLabel
  /// The git identity used as the snapshot commit author.
  @AppStorage(UserDefaultsSettings.gitUserNameKey) private var gitUserName = ""
  @AppStorage(UserDefaultsSettings.gitUserEmailKey)
  private var gitUserEmail = ""
  /// The saved LLM providers, loaded when the screen appears and after the
  /// provider sheet closes.
  @State private var providers: [LLMProvider] = []
  @State private var showingProviders = false
  /// The one accordion section that is open, or nil when all are closed.
  @State private var openSection: SettingsSection? = .providers
  /// The credited sources shown under Other → Credits, read once from
  /// `attribution.json`.
  @State private var credits: [Attribution] = Attribution.load()

  /// The provider the pickers show: the stored default when it still exists,
  /// otherwise the first provider.
  private var currentProvider: LLMProvider? {
    providers.first { $0.id == defaultProviderID } ?? providers.first
  }

  /// The model the picker shows: the current provider's default model.
  private var currentModelID: String {
    currentProvider?.resolvedDefaultModel ?? ""
  }

  /// Picking a provider makes it the default. Each provider keeps its own
  /// default model.
  private var defaultProviderBinding: Binding<String> {
    Binding(
      get: { currentProvider?.id ?? "" },
      set: { newID in defaultProviderID = newID },
    )
  }

  /// Sets the current provider's default model and saves the provider list.
  private var defaultModelBinding: Binding<String> {
    Binding(
      get: { currentModelID },
      set: { newModel in
        guard let index = providers
          .firstIndex(where: { $0.id == currentProvider?.id }) else { return }
        providers[index].defaultModel = newModel
        LLMProviderStore.save(providers)
      },
    )
  }

  /// The listen timeout as minutes, for the slider. Stored in seconds.
  private var listenMinutes: Binding<Double> {
    Binding(
      get: { listenTimeout / 60 },
      set: { listenTimeout = $0 * 60 },
    )
  }

  /// Binds one accordion row to `openSection`, so opening a row closes the
  /// others.
  private func expanded(_ section: SettingsSection) -> Binding<Bool> {
    Binding(
      get: { openSection == section },
      set: { isOpen in
        if isOpen {
          openSection = section
        } else if openSection == section {
          openSection = nil
        }
      },
    )
  }

  /// Voices for the system locale's language, grouped by quality (highest
  /// first) and sorted by name.
  private var groups: [(label: String, voices: [AVSpeechSynthesisVoice])] {
    let language = Locale.current.language.languageCode?.identifier ?? "en"
    let voices = AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix(language) }
    let tiers: [AVSpeechSynthesisVoiceQuality] = [.premium, .enhanced, .default]
    return tiers.compactMap { quality in
      let matches = voices
        .filter { $0.quality == quality }
        .sorted { $0.name < $1.name }
      return matches.isEmpty ? nil : (qualityLabel(quality), matches)
    }
  }

  var body: some View {
    GeometryReader { geometry in
      NavigationStack {
        Form {
          Section {
            DisclosureGroup(
              isExpanded: expanded(.providers),
              content: {
                // Each child is its own Form row, so the button is not sharing
                // a hit area with a picker.
                // Group {
                if providers.isEmpty {
                  VStack(alignment: .leading, spacing: vstackSpacing) {
                    Text(
                      "No providers yet. A provider is a server, such as oMLX or LM Studio, and the models it serves.",
                    )
                    .vaStyle(.note)
                    .foregroundStyle(.secondary)
                    Button("Add provider") {
                      showingProviders = true
                    }
                  } // VStack
                  .padding(.leading, vstackLPadding)
                } else {
                  VStack(alignment: .leading, spacing: vstackSpacing) {
                    Picker(
                      "Default provider",
                      selection: defaultProviderBinding,
                    ) {
                      ForEach(providers) { provider in
                        Text(provider.displayName).tag(provider.id)
                      }
                    }
                  } // VStack
                  .padding(.leading, vstackLPadding)
                  VStack(alignment: .leading, spacing: vstackSpacing) {
                    Picker("Default model", selection: defaultModelBinding) {
                      ForEach(currentProvider?.models ?? [],
                              id: \.id)
                      { model in
                        Text(model.displayName).tag(model.id)
                      }
                    }
                    .disabled(currentProvider?.models.isEmpty ?? true)
                  } // VStack
                  .padding(.leading, vstackLPadding)
                  if currentProvider?.models.isEmpty ?? true {
                    VStack(alignment: .leading, spacing: vstackSpacing) {
                      Text("Fetch models in the provider to choose a default.")
                        .vaStyle(.note)
                        .foregroundStyle(.secondary)
                    } // VStack
                    .padding(.leading, vstackLPadding)
                  }
                  VStack(alignment: .leading, spacing: vstackSpacing) {
                    Picker("Summary provider", selection: $summaryProviderID) {
                      ForEach(providers) { provider in
                        Text(provider.displayName).tag(provider.id)
                      }
                    }
                  } // VStack
                  .padding(.leading, vstackLPadding)
                }
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Button("Manage providers") {
                    VALogger.log.info("manage providers tapped")
                    guard !showingProviders else {
                      VALogger.log
                        .info("manage providers ignored: sheet already showing")
                      return
                    }
                    showingProviders = true
                  }
                } // VStack
              }, // content
              label: {
                Label("LLM Providers", systemImage: "server.rack")
                  .foregroundStyle(openSection == .providers ? Color
                    .blue : Color.primary)
              }, // label
            ) // DisclosureGroup
            DisclosureGroup(
              isExpanded: expanded(.listening),
              content: {
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text("Sleep when idle")
                  HStack {
                    Slider(value: listenMinutes, in: 1 ... 60, step: 1)
                    Text("\(Int(listenTimeout / 60)) min")
                      .monospacedDigit()
                      .frame(width: 60, alignment: .trailing)
                  }
                  Text(
                    "Listening returns to idle after this long without a signal above the wake margin.",
                  )
                  .vaStyle(.note)
                  .foregroundStyle(.secondary)
                } // VStack
                .padding(.leading, vstackLPadding)
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text("Ignore ambient noise")
                  HStack {
                    Slider(value: $ambientWakeDb, in: 0 ... 10, step: 0.5)
                    Text(ambientWakeDb
                      .formatted(.number.precision(.fractionLength(1))))
                      .monospacedDigit()
                      .frame(width: 40, alignment: .trailing)
                  }
                } // VStack
                .padding(.leading, vstackLPadding)
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text(
                    "The window level must rise this far above the ambient floor to open the wake gate.",
                  )
                  .vaStyle(.note)
                  .foregroundStyle(.secondary)
                  Toggle("Show mic level ring", isOn: $showMicLevel)
                  Toggle("Enable wake word", isOn: $enableWakeWord)
                } // VStack
                .padding(.leading, vstackLPadding)
              }, // content
              label: {
                Label("Agent: Listening", systemImage: "ear")
                  .foregroundStyle(openSection == .listening ? Color
                    .blue : Color.primary)
              },
            ) // DisclosureGroup
            DisclosureGroup(
              isExpanded: expanded(.speaking),
              content: {
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Picker("Voice", selection: $voiceID) {
                    ForEach(groups, id: \.label) { group in
                      Section(group.label) {
                        ForEach(group.voices, id: \.identifier) { voice in
                          Text(voice.name).tag(voice.identifier)
                        }
                      }
                    }
                  }
                  Toggle("Speak summary", isOn: $speakSummary)
                } // VStack
                .padding(.leading, vstackLPadding)
              }, // content
              label: {
                Label("Agent: Speaking", systemImage: "character.bubble")
                  .foregroundStyle(openSection == .speaking ? Color.blue : Color
                    .primary)
              }, // label
            ) // DisclosureGroup
            DisclosureGroup(
              isExpanded: expanded(.snapshot),
              content: {
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text("Name")
                  TextField("Git user.name", text: $gitUserName)
                    .textFieldStyle(.roundedBorder)
                } // VStack
                .padding(.leading, vstackLPadding)
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text("Email")
                  TextField("Git user.email", text: $gitUserEmail)
                    .textFieldStyle(.roundedBorder)
                  Text(
                    "Used as the author of snapshot commits. Confirmed once and reused for every imported project.",
                  )
                  .vaStyle(.note)
                  .foregroundStyle(.secondary)
                } // VStack
                .padding(.leading, vstackLPadding)
              }, // content
              label: {
                Label("Snapshot", systemImage: "shippingbox")
                  .foregroundStyle(
                    openSection == .snapshot ? Color.blue : Color.primary
                  )
              }, // label
            ) // DisclosureGroup
            DisclosureGroup(
              isExpanded: expanded(.other),
              content: {
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Text("Home label")
                  TextField(
                    UserDefaultsSettings.defaultHomeLabel,
                    text: $homeLabel,
                  )
                  .textFieldStyle(.roundedBorder)
                  Text(
                    "The outline's home node is the oldest node carrying this label. Blank uses Home.",
                  )
                  .vaStyle(.note)
                  .foregroundStyle(.secondary)
                } // VStack
                .padding(.leading, vstackLPadding)
                VStack(alignment: .leading, spacing: vstackSpacing) {
                  Section {
                    ForEach(credits) { entry in
                      AttributionRow(entry: entry)
                    }
                  } header: {
                    Text("Credits")
                  }
                } // VStack
                .padding(.leading, vstackLPadding)
              }, // content
              label: {
                Label("Other", systemImage: "document")
                  .foregroundStyle(openSection == .other ? Color.blue : Color
                    .primary)
              },
            ) // DisclosureGroup
          }
        }
        .navigationTitle("Settings")
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.clear)
        .onAppear {
          providers = LLMProviderStore.load()
          VALogger.log
            .info(
              "settings appeared defaultProvider=\(defaultProviderID) providers=\(providers.count)",
            )
        }
        .onChange(of: showingProviders) { _, value in
          VALogger.log.info("state showingProviders=\(value)")
        }
        .onChange(of: providers.count) { _, value in
          VALogger.log.info("state providers count=\(value)")
        }
        .onChange(of: defaultProviderID) { _, value in
          VALogger.log.info("state defaultProvider=\(value)")
        }
        .sheet(isPresented: $showingProviders, onDismiss: {
          VALogger.log.info("providers sheet dismissed")
          providers = LLMProviderStore.load()
        }) {
          LLMProviderSheet()
        }
        .onChange(of: voiceID) { _, identifier in
          // Play a sample in the newly selected voice.
          if let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            previewer.play(voice)
          }
        }
      }
      .frame(maxWidth: 750)
      .frame(maxHeight: geometry.size
        .height * 0.8) // Always 80% of the device height
      .clipShape(RoundedRectangle(cornerRadius: 24))
      .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
    }
  }

  /// Display label for a voice quality tier.
  private func qualityLabel(_ quality: AVSpeechSynthesisVoiceQuality)
    -> String
  {
    switch quality {
    case .premium: "Premium"
    case .enhanced: "Enhanced"
    default: "Default"
    }
  }
}

#Preview {
  BackgroundWrapper(blur: 10) {
    SettingsView()
  }
}
