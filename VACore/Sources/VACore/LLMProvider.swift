import Foundation

/// Fallback values for models discovered from a server, matching pi's catalog
/// fallbacks (`ai/catalog/define.ts`).
/// Pi has no per-API table, so the same values apply to every `api`. The user
/// can override any field.
public enum LLMModelDefaults {
  /// Context window used when the server does not say. Matches pi's fallback of
  /// 4096.
  public static let contextWindow = 4096
  /// Reply cap used when the server does not say. Matches pi's fallback of
  /// 4096.
  public static let maxTokens = 4096

  /// Builds a discovered model with pi's fallback metadata: text input, no
  /// reasoning, zero cost, no prompt cache.
  /// - Parameters:
  ///   - id: model id, as returned by `/v1/models`.
  ///   - api: wire protocol of the provider.
  ///   - baseUrl: base URL of the provider.
  ///   - provider: `zuid` text of the provider that serves the model.
  ///   - contextWindow: context window reported by the server. Nil uses the
  /// fallback.
  /// - Returns: a model with every required pi field set.
  public static func model(
    id: String, api: String, baseUrl: String, provider: String,
    contextWindow reported: Int? = nil,
  ) -> LLMModel {
    LLMModel(
      id: id,
      api: api,
      baseUrl: baseUrl,
      reasoning: false,
      input: [.text],
      cost: ModelCost(input: 0, output: 0, cacheRead: 0, cacheWrite: 0),
      contextWindow: reported ?? contextWindow,
      maxTokens: maxTokens,
      provider: provider,
    )
  }

  /// The system prompt for agent replies: how math should be written so the
  /// renderer can display it. Shaped as a static method so a per-provider
  /// variant can be added later without rework.
  /// - Returns: the prompt text.
  public static func inferenceSystemPrompt() -> String {
    "Write display formulas between `$$ … $$` and inline spans between `$ … $`. "
      + "Write currency plainly (`$5`), never inside math delimiters. "
      + "Keep `$` and `$$` out of code blocks. "
      + "Do not use `\\( … \\)` — it is not rendered."
  }

  /// The system prompt for summaries: plain prose, never math. The summary is
  /// spoken aloud and shown beside the reply, so math notation would be noise.
  /// Shaped as a static method like `inferenceSystemPrompt` so a per-provider
  /// variant can be added later without rework.
  /// - Returns: the prompt text.
  public static func summarySystemPrompt() -> String {
    "Summarize the user's prompt in one or two sentences. "
      + "Use plain prose — no math notation, no LaTeX, no markdown."
  }
}

/// A configured endpoint and the models it serves. Matches pi's
/// `providers.<id>` entry.
/// The API key is not encoded. It is stored in the Keychain, keyed by `zuid`.
public struct LLMProvider: Codable, Equatable, Hashable, Sendable,
  Identifiable, Summarizer
{
  /// IaPapo identity, generated once with `ZUID.create()`. Never changes. Keys
  /// the Keychain item.
  public let zuid: ZUID
  /// Same as `zuid.text`, for SwiftUI and for the `provider` field of its
  /// models.
  public var id: String { zuid.text }
  /// pi `name`: display name. Empty means use `id` (see `displayName`).
  public var name: String
  /// pi `baseUrl`: endpoint base URL.
  public var baseUrl: String
  /// pi `api`: wire protocol, such as `openai-completions`.
  public var api: String
  /// pi `apiKey`: bearer key. Not encoded; the store fills it from the Keychain
  /// by `zuid`.
  public var apiKey: String?
  /// pi `models`: models this provider serves. Discovered ids start with
  /// `LLMModelDefaults` metadata.
  public var models: [LLMModel]
  /// The model `send` uses when this provider is the default. Its `id`, from
  /// `models`.
  /// Empty means use the first model (see `resolvedDefaultModel`).
  public var defaultModel: String

  /// Keys written to storage. `apiKey` is deliberately absent.
  enum CodingKeys: String, CodingKey {
    case zuid, name, baseUrl, api, models, defaultModel
  }

  /// Creates a provider.
  /// - Parameters:
  ///   - zuid: identity. Defaults to a new `ZUID`; pass one only when
  /// restoring.
  ///   - name: display name. Empty falls back to `id`.
  ///   - baseUrl: endpoint base URL.
  ///   - api: wire protocol.
  ///   - apiKey: optional bearer key.
  ///   - models: models served by this provider.
  ///   - defaultModel: the default model's `id`. Empty means the first model.
  public init(
    zuid: ZUID = ZUID.create(),
    name: String = "",
    baseUrl: String,
    api: String,
    apiKey: String? = nil,
    models: [LLMModel] = [],
    defaultModel: String = "",
  ) {
    self.zuid = zuid
    self.name = name
    self.baseUrl = baseUrl
    self.api = api
    self.apiKey = apiKey
    self.models = models
    self.defaultModel = defaultModel
  }

  /// Reads a saved provider. Saves from before `defaultModel` existed decode
  /// with it empty.
  /// - Parameter decoder: the decoder holding the saved provider.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    zuid = try container.decode(ZUID.self, forKey: .zuid)
    name = try container.decode(String.self, forKey: .name)
    baseUrl = try container.decode(String.self, forKey: .baseUrl)
    api = try container.decode(String.self, forKey: .api)
    models = try container.decode([LLMModel].self, forKey: .models)
    defaultModel = try container.decodeIfPresent(
      String.self,
      forKey: .defaultModel,
    ) ?? ""
  }

  /// The model id to send: `defaultModel` when this provider still serves it,
  /// otherwise its first model.
  public var resolvedDefaultModel: String {
    model(id: defaultModel)?.id ?? models.first?.id ?? ""
  }

  /// The default provider: Apple's on-device Foundation Models, with one fixed
  /// model `system`.
  /// It has no endpoint (`baseUrl` is empty) and no key. Its `zuid` is fixed so
  /// the identity is stable across launches.
  /// The model's context window comes from
  /// `AppleFoundationModelsClient.contextSize`; `maxTokens` uses
  /// `LLMModelDefaults`.
  /// Requires iOS 27.0 or later.
  public static var appleFoundationModels: LLMProvider {
    let zuid = try! ZUID.fromString("07XD5vl_57JAKovSmUMuVu")
    let api = "apple-foundation-models"
    return LLMProvider(
      zuid: zuid,
      name: "apple-foundation-model",
      baseUrl: "",
      api: api,
      models: [
        LLMModelDefaults.model(
          id: "system", api: api, baseUrl: "", provider: zuid.text,
          contextWindow: AppleFoundationModelsClient.contextSize,
        ),
      ],
    )
  }

  /// System instruction sent by `testChat()`. Asks the model to repeat a fact
  /// in every reply, which shows whether it follows instructions.
  public static let testSystemInstruction = "Include the capital of France in every response"
  /// User question sent by `testChat()`.
  public static let testUserQuestion = "Hello! What is the capital of Italy?"

  /// Sends the test conversation (`testSystemInstruction`, `testUserQuestion`)
  /// through this provider's client.
  /// Uses the first model, or `system` when the provider has none. Requires
  /// `apiKey` to be set for keyed servers.
  /// - Returns: the model's reply text.
  public func testChat() async throws -> String {
    let model = models.first?.id ?? "system"
    VALogger.log.info("test provider=\(displayName) model=\(model)")
    let messages = [
      LLMMessage(role: .system, content: Self.testSystemInstruction),
      LLMMessage(role: .user, content: Self.testUserQuestion),
    ]
    return try await client.chat(messages, model: model)
  }

  /// Sends the conversation, streaming events. Reasoning events are in-turn
  /// only.
  /// - Parameters:
  ///   - messages: all prior turns plus the new user message, oldest first.
  ///   - model: the model id to request.
  ///   - sampling: how the reply is chosen.
  /// - Returns: the stream of events.
  public func chatStream(
    _ messages: [LLMMessage],
    model: String,
    sampling: SamplingMode = .sampled,
  ) async throws -> AsyncThrowingStream<LLMStreamEvent, Error> {
    try await client.chatStream(messages, model: model, sampling: sampling)
  }

  /// Sends one user prompt through this provider's client.
  /// - Parameters:
  ///   - prompt: the user's text, sent as the only message.
  ///   - model: the model id to request.
  /// - Returns: the model's reply text.
  public func send(
    _ prompt: String,
    model: String,
    sampling: SamplingMode = .sampled,
  ) async throws -> String {
    try await client.chat(
      [
        LLMMessage(role: .system, content: LLMModelDefaults.summarySystemPrompt()),
        LLMMessage(role: .user, content: prompt),
      ],
      model: model,
      sampling: sampling,
    )
  }

  /// Summarizes `text` with this provider's resolved default model.
  /// - Parameter text: the text to summarize.
  /// - Returns: the summary text.
  public func summarize(_ text: String,
                        sampling: SamplingMode) async throws -> String
  {
    try await send(
      Self.summaryPrompt(for: text),
      model: resolvedDefaultModel,
      sampling: sampling,
    )
  }

  /// The prompt that asks a model to summarize `text`.
  /// - Parameter text: the text to summarize.
  /// - Returns: the instruction followed by the text.
  public static func summaryPrompt(for text: String) -> String {
    "Summarize the following text in 3 simple sentences, omitting data:\n\n" +
      text
  }

  /// The client for this provider's `api`: Apple's on-device model, or an
  /// OpenAI-compatible server.
  private var client: any LLMClient {
    if api == "apple-foundation-models" {
      return AppleFoundationModelsClient()
    }
    return OpenAICompletionsClient(baseUrl: baseUrl, apiKey: apiKey)
  }

  /// The name to show: `name` when set, otherwise `id`.
  public var displayName: String {
    name.isEmpty ? id : name
  }

  /// Adds a model discovered from the server, unless a model with the same id
  /// exists.
  /// The server's context window is used when reported; otherwise pi's
  /// fallbacks apply.
  /// - Parameter discovered: the model as listed by `/v1/models`.
  public mutating func addDiscoveredModel(_ discovered: DiscoveredModel) {
    guard !models.contains(where: { $0.id == discovered.id }) else { return }
    models.append(
      LLMModelDefaults.model(
        id: discovered.id, api: api, baseUrl: baseUrl, provider: id,
        contextWindow: discovered.maxModelLen,
      ))
  }

  /// Replaces the models with the discovered ones. A model still listed keeps
  /// its saved settings; a model the server no longer lists is dropped.
  /// - Parameter discovered: the models as listed by `/v1/models`.
  public mutating func replaceDiscoveredModels(_ discovered: [
    DiscoveredModel
  ]) {
    let saved = models
    models = discovered.map { found in
      saved.first { $0.id == found.id }
        ?? LLMModelDefaults.model(
          id: found.id, api: api, baseUrl: baseUrl, provider: id,
          contextWindow: found.maxModelLen,
        )
    }
  }

  /// The model with the given id, if this provider serves it.
  /// - Parameter modelID: model id to find.
  public func model(id modelID: String) -> LLMModel? {
    models.first { $0.id == modelID }
  }
}

/// Produces a short summary of a text. Callers depend only on this protocol.
public protocol Summarizer: Sendable {
  /// - Parameters:
  ///   - text: the text to summarize.
  ///   - sampling: how the summary is chosen. Summaries default to greedy.
  /// - Returns: the summary text.
  /// - Throws: the underlying provider error.
  func summarize(_ text: String, sampling: SamplingMode) async throws -> String
}

public extension Summarizer {
  /// Summarizes greedily, so the same text gives the same summary for one
  /// model version.
  func summarize(_ text: String) async throws -> String {
    try await summarize(text, sampling: .greedy)
  }
}
