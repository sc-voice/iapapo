import Foundation
import Testing
@testable import VACore

/// Serves a canned SSE response, so streaming tests never touch the network.
private final class StubProtocol: URLProtocol {
  nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?

  override class func canInit(with _: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest)
    -> URLRequest { request }

  override func startLoading() {
    guard let handler = StubProtocol.handler else { return }
    let (status, body) = handler(request)
    let response = HTTPURLResponse(
      url: request.url!,
      statusCode: status,
      httpVersion: nil,
      headerFields: ["Content-Type": "text/event-stream"],
    )!
    client?.urlProtocol(
      self,
      didReceive: response,
      cacheStoragePolicy: .notAllowed,
    )
    client?.urlProtocol(self, didLoad: body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

private func stubbedSession() -> URLSession {
  let config = URLSessionConfiguration.ephemeral
  config.protocolClasses = [StubProtocol.self]
  return URLSession(configuration: config)
}

@Suite(.serialized)
struct OpenAICompletionsStreamTests {
  @Test func streamsReasoningThenTextThenDone() async throws {
    StubProtocol.handler = { _ in
      let body =
        "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"France is a country\"}}]}\n\n"
        + "data: {\"choices\":[{\"delta\":{\"content\":\"The capital of \"}}]}\n\n"
        + "data: {\"choices\":[{\"delta\":{\"content\":\"France is Paris.\"},\"finish_reason\":\"stop\"}]}\n\n"
        + "data: [DONE]\n\n"
      return (200, Data(body.utf8))
    }
    let client = OpenAICompletionsClient(
      baseUrl: "http://stub/v1", session: stubbedSession(),
    )
    var events: [LLMStreamEvent] = []
    let stream = try await client.chatStream(
      [LLMMessage(role: .user, content: "Capital of France")],
      model: "m",
      sampling: .sampled,
    )
    for try await event in stream {
      events.append(event)
    }
    #expect(events == [
      .reasoning("France is a country"),
      .text("The capital of "),
      .text("France is Paris."),
      .done(finishReason: "stop"),
    ])
  }

  @Test func reasoningPrecedesTextWhenAggregatedInOneDelta() async throws {
    StubProtocol.handler = { _ in
      let body =
        "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"think\",\"content\":\"reply\"}}]}\n\n"
        + "data: [DONE]\n\n"
      return (200, Data(body.utf8))
    }
    let client = OpenAICompletionsClient(
      baseUrl: "http://stub/v1", session: stubbedSession(),
    )
    var events: [LLMStreamEvent] = []
    let stream = try await client.chatStream(
      [LLMMessage(role: .user, content: "hi")],
      model: "m",
      sampling: .sampled,
    )
    for try await event in stream {
      events.append(event)
    }
    #expect(events == [.reasoning("think"), .text("reply"), .done(finishReason: nil)])
  }

  @Test func reportsLengthFinishReason() async throws {
    StubProtocol.handler = { _ in
      let body =
        "data: {\"choices\":[{\"delta\":{\"content\":\"partial\"},\"finish_reason\":\"length\"}]}\n\n"
        + "data: [DONE]\n\n"
      return (200, Data(body.utf8))
    }
    let client = OpenAICompletionsClient(
      baseUrl: "http://stub/v1", session: stubbedSession(),
    )
    var events: [LLMStreamEvent] = []
    let stream = try await client.chatStream(
      [LLMMessage(role: .user, content: "hi")],
      model: "m",
      sampling: .sampled,
    )
    for try await event in stream {
      events.append(event)
    }
    #expect(events == [.text("partial"), .done(finishReason: "length")])
  }

  @Test func existentialDispatchUsesTheStreamingOverride() async throws {
    // The provider holds `any LLMClient`; the streaming path must dispatch to
    // the conformer, not the non-streaming default.
    StubProtocol.handler = { _ in
      let body =
        "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"think\"}}]}\n\n"
        + "data: [DONE]\n\n"
      return (200, Data(body.utf8))
    }
    let client: any LLMClient = OpenAICompletionsClient(
      baseUrl: "http://stub/v1", session: stubbedSession(),
    )
    var events: [LLMStreamEvent] = []
    let stream = try await client.chatStream(
      [LLMMessage(role: .user, content: "hi")],
      model: "m",
      sampling: .sampled,
    )
    for try await event in stream {
      events.append(event)
    }
    #expect(events == [.reasoning("think"), .done(finishReason: nil)])
  }

  @Test func rejectsNonSuccessStatus() async throws {
    StubProtocol.handler = { _ in (500, Data()) }
    let client = OpenAICompletionsClient(
      baseUrl: "http://stub/v1", session: stubbedSession(),
    )
    let stream = try await client.chatStream(
      [LLMMessage(role: .user, content: "hi")],
      model: "m",
      sampling: .sampled,
    )
    await #expect(throws: LLMClientError.badStatus(500)) {
      for try await _ in stream {}
    }
  }
}
