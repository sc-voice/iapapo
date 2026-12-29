//
//  ChatController.swift
//  VA
//

import Foundation
import Observation
import SwiftUI
import VACore
#if canImport(UIKit)
import UIKit
#endif

/// The app's chat flow: the prompt → LLM → turn pipeline. Owns the prompt the
/// user types, the turn being shown, the shadow turn that accumulates the
/// stream, and the speaking of summaries. Views bind to it. The voice pipeline
/// is not its concern beyond the pending-speech move.
@MainActor
@Observable
final class ChatController {
  /// The prompt the user types. Owned here; the view renders it.
  var promptEntry = ""
  /// The prompt's insertion point, moved to the end when speech is appended.
  var promptSelection: TextSelection?
  /// The wait before pending speech moves into `promptEntry`. Restarted by each
  /// user edit and each new commit.
  private var moveTask: Task<Void, Never>?
  /// How long the prompt stays unchanged before pending speech moves in.
  static let promptIdleTime = Duration.milliseconds(500)
  /// The turn shown above the prompt. A new submit replaces it.
  var currentTurn: ChatTurn?
  /// The section the user is watching in the turn's tab view. Updates propagate
  /// from the shadow to the observed turn only when this tab is selected.
  var observedSection: ChatTurnView.Section = .reply
  /// The shadow turn the stream accumulates in. Copied section-by-section as
  /// the user switches tabs, and in full at turn end. Nil when no turn is in flight.
  var shadowTurn: ChatTurn?
  /// The default provider, as chosen in Settings. Its default model is on the
  /// provider.
  private var defaultProviderID: String {
    UserDefaults.standard.string(forKey: LLMProviderStore.defaultProviderKey) ?? ""
  }
  /// The provider that writes the turn summary, as chosen in Settings.
  private var summaryProviderID: String {
    UserDefaults.standard.string(forKey: LLMProviderStore.summaryProviderKey)
      ?? LLMProvider.appleFoundationModels.id
  }
  /// Whether a new turn summary is spoken aloud, as chosen in Settings.
  private var speakSummary: Bool {
    UserDefaults.standard.object(forKey: UserDefaultsSettings.speakSummaryKey) as? Bool ?? true
  }
  /// the Settings button shows.
  var offerSettings = false

  /// Sends the prompt to the default provider and model as a new turn,
  /// replacing
  /// `currentTurn`. The reply arrives in one piece; errors show as the reply.
  func submitPrompt() {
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
    // A new prompt always opens on the Prompt tab.
    observedSection = .prompt
    offerSettings = false
    promptEntry = ""
    turn.beginThinking()
    // The agent thinks while the reply is pending, then returns to the state it
    // was in.
    let previous = voiceAgent.state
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
            turn.appendThought(delta)
            if !loggedThoughtDelta {
              VALogger.log.debug("thought delta (\(delta.count) chars) shadow=\(shadow.agentThought.count) observed=\(turn.agentThought.count)")
              loggedThoughtDelta = true
            }
          case let .text(delta):
            shadow.appendReply(delta)
            turn.appendReply(delta)
            if !loggedReplyDelta {
              VALogger.log.debug("reply delta (\(delta.count) chars) shadow=\(shadow.agentResponse.count) observed=\(turn.agentResponse.count)")
              loggedReplyDelta = true
            }
          case let .done(finishReason):
            VALogger.log.info("stream done (finishReason: \(finishReason))")
            if finishReason == "length" {
              shadow.markTruncated()
              turn.markTruncated()
            }
          }
        }
      } catch {
        let error = "Error: \(error.localizedDescription)"
        shadow.updateReply(error)
        turn.updateReply(error)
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
  func copyShadowSection(_ section: ChatTurnView.Section) {
    guard let shadow = shadowTurn, let turn = currentTurn else { return }
    VALogger.log.debug("copying shadow section: \(section)")
    switch section {
    case .prompt:
      break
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
    Task {
      var loggedThoughtDelta = false
      var loggedReplyDelta = false
      do {
        let summary = try await provider.send(text, model: model)
        VALogger.log.info("summary arrived (\(summary.count) chars)")
        turn.updateSummary(summary)
        // The summary shows in the Prompt tab too, so it always goes to the visible turn.
        observed.updateSummary(summary)
        if speakSummary { speakSummaryNow(summary) }
      } catch {
        let error = "Error: \(error.localizedDescription)"
        turn.updateSummary(error)
        observed.updateSummary(error)
      }
    }
  }

  /// Speaks a summary as soon as it arrives. The agent is `.speaking` while it
  /// plays,
  /// then returns to the state it was in.
  /// - Parameter summary: the text to speak.
  private func speakSummaryNow(_ summary: String) {
    let previous = voiceAgent.state
    voiceAgent.send(VAEvent(
      action: .set,
      noun: .voiceAgentState,
      value: VAState.speaking.rawValue,
    ))
    voiceSpeaker.say(summary) {
      self.restoreAgentState(previous)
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

  /// Restarts the wait, then moves pending speech into `promptEntry` if it is
  /// still pending.
  func scheduleMove() {
    moveTask?.cancel()
    moveTask = Task {
      try? await Task.sleep(for: Self.promptIdleTime)
      guard !Task.isCancelled else { return }
      let text = voiceService.speech.takePending()
      guard !text.isEmpty else { return }
      let joined = self.promptEntry.isEmpty ? text : self.promptEntry + "\n" + text
      self.promptEntry = joined
      // Move the insertion point to the new end, so the field scrolls to it.
      self.promptSelection = TextSelection(insertionPoint: joined.endIndex)
    }
  }
}

/// The app's one chat flow, created once at launch.
@MainActor let activeChat = ChatController()
