import Foundation

/// Parses SSE lines from an `openai-completions` stream into stream events.
/// Pure — no network, no actor — so it can be tested without a session.
///
/// Reasoning field variants come from pi's `openai-completions-reasoning.ts`:
/// `reasoning_content`, `reasoning`, `reasoning_text`. The first non-empty
/// field wins per chunk (pi's dedupe), so a server that sends the same
/// reasoning in two fields counts it once.
struct SSEStreamParser {
  /// One decoded SSE chunk. Only the fields the app reads.
  struct Chunk: Decodable {
    struct Delta: Decodable {
      let content: String?
      let reasoning_content: String?
      let reasoning: String?
      let reasoning_text: String?
    }

    struct Choice: Decodable {
      let delta: Delta?
      let finish_reason: String?
    }

    let choices: [Choice]
  }

  /// The latest `finish_reason` seen, carried into the `.done` event.
  private(set) var finishReason: String?
  /// Whether the terminal `.done` event has been emitted.
  private var doneEmitted = false

  /// Parses one SSE line and returns the events it carries, in order.
  /// Non-data lines (`event:`, `id:`, `retry:`, comments, blanks) yield
  /// nothing.
  /// - Parameter line: a single SSE line, without its terminator.
  /// - Throws: `LLMClientError.malformedResponse` when a `data:` payload is not
  /// a valid JSON chunk.
  mutating func events(forLine line: String) throws -> [LLMStreamEvent] {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.hasPrefix(":") else { return [] }
    guard trimmed.hasPrefix("data:") else { return [] }
    let data = String(trimmed.dropFirst("data:".count))
      .trimmingCharacters(in: .whitespaces)
    if data == "[DONE]" {
      guard !doneEmitted else { return [] }
      doneEmitted = true
      return [.done(finishReason: finishReason)]
    }
    let chunk: Chunk
    do {
      chunk = try JSONDecoder().decode(Chunk.self, from: Data(data.utf8))
    } catch {
      throw LLMClientError.malformedResponse
    }
    var events: [LLMStreamEvent] = []
    for choice in chunk.choices {
      if let reason = choice.finish_reason { finishReason = reason }
      guard let delta = choice.delta else { continue }
      // Reasoning before content: some proxies aggregate both into one delta,
      // and the thinking block must precede the text block.
      if let reasoning = Self.reasoningText(delta) {
        events.append(.reasoning(reasoning))
      }
      if let content = delta.content, !content.isEmpty {
        events.append(.text(content))
      }
    }
    return events
  }

  /// Emits the terminal `.done` event if the stream ended without `[DONE]`.
  /// Returns nothing once `.done` has been emitted.
  mutating func finish() -> [LLMStreamEvent] {
    guard !doneEmitted else { return [] }
    doneEmitted = true
    return [.done(finishReason: finishReason)]
  }

  /// The reasoning delta of one chunk: the first non-empty reasoning field
  /// wins, in pi's field order.
  private static func reasoningText(_ delta: Chunk.Delta) -> String? {
    for text in [
      delta.reasoning_content,
      delta.reasoning,
      delta.reasoning_text,
    ] {
      if let text, !text.isEmpty { return text }
    }
    return nil
  }
}
