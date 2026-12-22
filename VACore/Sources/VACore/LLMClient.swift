import Foundation

/// One turn of a conversation, sent to an `LLMClient`.
public struct LLMMessage: Sendable, Equatable {
  /// Who wrote the message.
  public enum Role: String, Sendable, Equatable {
    case system, user, assistant
  }

  /// Speaker of this message.
  public let role: Role
  /// Text of this message.
  public let content: String

  /// Creates a message.
  /// - Parameters:
  ///   - role: who wrote the message.
  ///   - content: text of the message.
  public init(role: Role, content: String) {
    self.role = role
    self.content = content
  }
}

/// Errors from `LLMClient` implementations.
public enum LLMClientError: Error, Equatable {
  /// The conversation does not end with a user message, so there is nothing to
  /// reply to.
  case lastMessageNotUser
  /// The server answered with a non-2xx status.
  case badStatus(Int)
  /// The response body does not have the expected shape.
  case malformedResponse
  /// The base URL cannot be used to build the endpoint URL.
  case invalidBaseURL
  /// Apple's on-device model cannot be used now. The associated text says what
  /// the user can do.
  case appleModelUnavailable(String)
}

extension LLMClientError: LocalizedError {
  /// The text to show for `appleModelUnavailable`. Other cases keep the
  /// system's description.
  public var errorDescription: String? {
    if case let .appleModelUnavailable(message) = self { return message }
    return nil
  }
}

/// A chat backend, such as Apple's on-device model or an OpenAI-compatible
/// server.
/// Each call sends the whole conversation, because implementations keep no
/// state between calls.
public protocol LLMClient: Sendable {
  /// Sends the conversation and returns the assistant's next reply.
  /// - Parameters:
  ///   - messages: all prior turns plus the new user message, oldest first. A
  /// system message, if any, may come first.
  ///   - model: model id from the provider's `models`. Implementations with one
  /// fixed model may ignore it.
  /// - Parameter sampling: how the reply is chosen. `.greedy` is repeatable for
  /// one model version; `.sampled` varies between runs.
  /// - Returns: the assistant's reply text.
  func chat(
    _ messages: [LLMMessage],
    model: String,
    sampling: SamplingMode,
  ) async throws -> String

  /// Sends the conversation, streaming events. Clients with a real streaming
  /// path override the default (non-streaming) implementation.
  /// - Parameters:
  ///   - messages: all prior turns plus the new user message, oldest first.
  ///   - model: model id from the provider's `models`.
  ///   - sampling: how the reply is chosen.
  /// - Returns: the stream of events.
  func chatStream(
    _ messages: [LLMMessage],
    model: String,
    sampling: SamplingMode,
  ) async throws -> AsyncThrowingStream<LLMStreamEvent, Error>
}

/// How a model chooses its reply.
public enum SamplingMode: Sendable, Equatable {
  /// Always the most likely token, so the same input gives the same output
  /// for one model version.
  case greedy
  /// Sampled from the model's distribution, so output varies between runs.
  case sampled
}

public extension LLMClient {
  /// Sends with sampled output, the default for chat replies.
  func chat(_ messages: [LLMMessage], model: String) async throws -> String {
    try await chat(messages, model: model, sampling: .sampled)
  }
}

/// One event from a streaming `LLMClient`.
public enum LLMStreamEvent: Sendable, Equatable {
  /// Reasoning (thought) delta, in order. In-turn only — rendered gray and
  /// never committed to the transcript.
  case reasoning(String)
  /// Reply text delta, in order.
  case text(String)
  /// The stream ended. `finishReason` is the server's `finish_reason`
  /// (e.g. `"stop"`, `"length"`), or nil when the stream ended without one.
  case done(finishReason: String?)
}

extension LLMClient {
  /// Streams through the non-streaming path: the reply arrives as one `.text`
  /// event and there is no reasoning. Clients with a real streaming path
  /// override it.
  /// - Parameters:
  ///   - messages: all prior turns plus the new user message, oldest first.
  ///   - model: model id from the provider's `models`.
  ///   - sampling: how the reply is chosen.
  /// - Returns: the stream of events.
  public func chatStream(_ messages: [LLMMessage],
                  model: String,
                  sampling: SamplingMode) async throws
    -> AsyncThrowingStream<LLMStreamEvent, Error>
  {
    let reply = try await chat(messages, model: model, sampling: sampling)
    return AsyncThrowingStream { continuation in
      continuation.yield(.text(reply))
      continuation.yield(.done(finishReason: nil))
      continuation.finish()
    }
  }
}
