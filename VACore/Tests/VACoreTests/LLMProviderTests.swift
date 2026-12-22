import Foundation
import Testing

@testable import VACore

@Test func providerEncodingOmitsAPIKey() throws {
  let provider = LLMProvider(
    name: "Local",
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
    apiKey: "secret",
  )
  let data = try JSONEncoder().encode(provider)
  let text = String(decoding: data, as: UTF8.self)
  #expect(!text.contains("secret"))
  #expect(!text.contains("apiKey"))
}

@Test func providerRoundTripKeepsFieldsExceptAPIKey() throws {
  let original = LLMProvider(
    name: "Local",
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
    apiKey: "secret",
  )
  let decoded = try JSONDecoder().decode(
    LLMProvider.self,
    from: JSONEncoder().encode(original),
  )
  #expect(decoded.zuid == original.zuid)
  #expect(decoded.name == "Local")
  #expect(decoded.baseUrl == original.baseUrl)
  #expect(decoded.api == original.api)
  #expect(decoded.apiKey == nil)
}

@Test func discoveredModelUsesPiFallbacks() {
  var provider = LLMProvider(
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
  )
  provider.addDiscoveredModel(DiscoveredModel(id: "gemma-test"))
  let model = provider.model(id: "gemma-test")
  #expect(model?.contextWindow == 4096)
  #expect(model?.maxTokens == 4096)
  #expect(model?.input == [.text])
  #expect(model?.reasoning == false)
  #expect(model?.baseUrl == provider.baseUrl)
  #expect(model?.api == provider.api)
  #expect(model?.provider == provider.id)
}

@Test func discoveredModelUsesServerContextWindowWhenReported() {
  var provider = LLMProvider(
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
  )
  provider.addDiscoveredModel(DiscoveredModel(id: "m", maxModelLen: 131_072))
  #expect(provider.model(id: "m")?.contextWindow == 131_072)
  #expect(provider.model(id: "m")?.maxTokens == 4096)
}

@Test func discoveringTheSameModelTwiceAddsOnce() {
  var provider = LLMProvider(
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
  )
  provider.addDiscoveredModel(DiscoveredModel(id: "m"))
  provider.addDiscoveredModel(DiscoveredModel(id: "m"))
  #expect(provider.models.count == 1)
}

@Test func replacingDiscoveredModelsDropsStaleAndKeepsSettings() {
  var provider = LLMProvider(
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
  )
  provider.addDiscoveredModel(DiscoveredModel(id: "old"))
  provider.addDiscoveredModel(DiscoveredModel(id: "kept"))
  provider.models[1].contextWindow = 131_072
  provider.replaceDiscoveredModels([DiscoveredModel(id: "kept"), DiscoveredModel(id: "new")])
  #expect(provider.models.map(\.id) == ["kept", "new"])
  #expect(provider.model(id: "kept")?.contextWindow == 131_072)
}

@Test func userOverrideSurvivesRoundTrip() throws {
  var provider = LLMProvider(
    baseUrl: "http://localhost:8080/v1",
    api: "openai-completions",
  )
  provider.addDiscoveredModel(DiscoveredModel(id: "m"))
  provider.models[0].contextWindow = 131_072
  let decoded = try JSONDecoder().decode(
    LLMProvider.self,
    from: JSONEncoder().encode(provider),
  )
  #expect(decoded.model(id: "m")?.contextWindow == 131_072)
}

@Test func appleFoundationModelsDefaultIsFixed() {
  let provider = LLMProvider.appleFoundationModels
  #expect(provider.api == "apple-foundation-models")
  #expect(provider.name == "apple-foundation-model")
  #expect(provider.baseUrl.isEmpty)
  #expect(provider.apiKey == nil)
  #expect(provider.model(id: "system") != nil)
  #expect(LLMProvider.appleFoundationModels.id == provider.id)
}

@Test func summaryPromptAsksForBriefSummaryOfText() {
  let prompt = LLMProvider.summaryPrompt(for: "ZUIDs sort by time.")

  #expect(prompt.hasPrefix("Summarize the following text in 3 simple sentences"))
  #expect(prompt.hasSuffix("ZUIDs sort by time."))
}

/// Integration test: needs the on-device Apple model. Checks shape, not wording,
/// since the model's output varies between runs.
@Test(
  .tags(.integration),
  .enabled(
    if: ProcessInfo.processInfo.environment["VA_INTEGRATION"] != nil,
    "set VA_INTEGRATION=1 to run tests that use the on-device model",
  ),
)
func appleProviderSummarizesText() async throws {
  let text = """
    A ZUID is a 22-character identifier. It sorts by creation time, and its \
    short form lets people and agents refer to nodes by a few characters.
    """

  let summary = try await LLMProvider.appleFoundationModels.summarize(text)

  let sentences = summary.filter { ".!?".contains($0) }.count

  #expect(!summary.isEmpty)
  #expect((2 ... 4).contains(sentences))
}

/// Parity with `fm`: the reference is the greedy output of
/// `fm respond -g` on the same prompt, captured 2026-12-03 with
/// scripts/summarize.sh. Compares word sets, not wording, since the model
/// varies between runs.
@Test(
  .tags(.integration),
  .enabled(
    if: ProcessInfo.processInfo.environment["VA_INTEGRATION"] != nil,
    "set VA_INTEGRATION=1 to run tests that use the on-device model",
  ),
)
func appleSummaryOverlapsFMReference() async throws {
  let text = "A ZUID is a 22-character identifier. It sorts by creation time, and its short form lets people and agents refer to nodes by a few characters."
  let reference = "A ZUID is a unique identifier. It organizes nodes based on when they were created. A short version allows quick reference."

  let summary = try await LLMProvider.appleFoundationModels.summarize(text)
  let overlap = jaccard(wordSet(summary), wordSet(reference))

  #expect(overlap >= 0.5)
}

@Test func inferenceSystemPromptCarriesMathRules() {
  let prompt = LLMModelDefaults.inferenceSystemPrompt()
  #expect(prompt.contains("$$ … $$"))
  #expect(prompt.contains("$ … $"))
  #expect(prompt.contains("currency"))
  #expect(prompt.contains("code blocks"))
  #expect(prompt.contains("not rendered"))
}

@Test func summarySystemPromptAvoidsMath() {
  let prompt = LLMModelDefaults.summarySystemPrompt()
  #expect(!prompt.contains("$$"))
  #expect(!prompt.contains("$ … $"))
  #expect(prompt.contains("plain prose"))
}

/// Lowercased words of `text`, for overlap comparisons.
func wordSet(_ text: String) -> Set<String> {
  Set(
    text.lowercased()
      .split { !($0.isLetter || $0.isNumber || $0 == "-") }
      .map(String.init)
  )
}

/// Jaccard overlap of two word sets: shared words over all distinct words.
func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
  let union = a.union(b).count
  return union == 0 ? 0 : Double(a.intersection(b).count) / Double(union)
}
