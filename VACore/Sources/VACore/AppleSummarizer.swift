import Foundation

#if canImport(FoundationModels)
  /// `Summarizer` backed by Apple's on-device model. It needs no endpoint or
  /// key. It uses `LLMProvider.summaryPrompt`, the prompt every summary uses.
  public struct AppleSummarizer: Summarizer {
    /// Creates a summarizer for the default on-device model.
    public init() {}

    /// - Parameters:
    ///   - text: the text to summarize.
    ///   - sampling: how the summary is chosen.
    /// - Returns: the summary text.
    /// - Throws: `LLMClientError.appleModelUnavailable` if the model is off.
    public func summarize(_ text: String, sampling: SamplingMode) async throws -> String {
      try await AppleFoundationModelsClient().chat(
        [LLMMessage(role: .user, content: LLMProvider.summaryPrompt(for: text))],
        model: "system",
        sampling: sampling,
      )
    }
  }
#endif
