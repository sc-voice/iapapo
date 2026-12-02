import Foundation
import Testing
@testable import VACore

@Test func defaultModelRoundTripsThroughJSON() throws {
  let provider = LLMProvider(
    baseUrl: "http://example.test",
    api: "openai-completions",
    defaultModel: "gemma",
  )
  let data = try JSONEncoder().encode(provider)
  let decoded = try JSONDecoder().decode(LLMProvider.self, from: data)
  #expect(decoded.defaultModel == "gemma")
}

@Test func savedProviderWithoutDefaultModelDecodesAsEmpty() throws {
  let provider = LLMProvider(
    baseUrl: "http://example.test",
    api: "openai-completions",
    defaultModel: "gemma",
  )
  let data = try JSONEncoder().encode(provider)
  var object = try #require(try JSONSerialization
    .jsonObject(with: data) as? [String: Any])
  object.removeValue(forKey: "defaultModel")
  let legacy = try JSONSerialization.data(withJSONObject: object)
  let decoded = try JSONDecoder().decode(LLMProvider.self, from: legacy)
  #expect(decoded.defaultModel == "")
}

@Test func resolvedDefaultModelIsEmptyWithNoModels() {
  let provider = LLMProvider(
    baseUrl: "http://example.test",
    api: "openai-completions",
    defaultModel: "gemma",
  )
  #expect(provider.resolvedDefaultModel == "")
}
