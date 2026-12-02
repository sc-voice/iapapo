import Observation

/// Where a turn is in its exchange. `status` moves forward: new, thinking
/// (request sent, no reply text yet), replying (reply text arriving), finished.
public enum ChatTurnStatus: Sendable, Equatable {
  case new
  case thinking
  case replying
  case finished
}

/// One exchange with the agent. The reply streams in and the turn finishes when
/// the stream ends. A summary can arrive at any time, from another agent.
/// Observable, so views follow the reply and summary as they change.
@MainActor
@Observable
public final class ChatTurn {
  /// Time-ordered id, so turns sort by when they started.
  public let id: ZUID
  /// What the user said or typed.
  public let userPrompt: String
  /// The reply so far. Grows with `appendReply`, or is replaced by
  /// `updateReply`.
  public private(set) var agentResponse = ""
  /// The latest summary from a summarizing agent. Nil until `updateSummary`
  /// runs.
  public private(set) var agentSummary: String?
  /// Time from creation to `finish`. Nil until the turn finishes.
  public private(set) var agentLatency: Duration?
  /// Where the turn is in its exchange. Independent of `agentSummary`.
  public private(set) var status: ChatTurnStatus = .new
  /// When the turn began, the start of the latency measurement.
  private let startedAt: ContinuousClock.Instant

  /// Starts a turn. The latency clock starts now.
  /// - Parameters:
  ///   - id: the turn's id. Defaults to a new ZUID.
  ///   - userPrompt: what the user sent.
  public init(id: ZUID = .create(), userPrompt: String) {
    self.id = id
    self.userPrompt = userPrompt
    startedAt = ContinuousClock.now
  }

  /// Whether `finish` has run.
  public var isFinished: Bool { agentLatency != nil }

  /// The summary if one has arrived, otherwise the full reply.
  public var summary: String { agentSummary ?? agentResponse }

  /// Marks the request as sent and waiting for reply text. Does nothing once
  /// the turn has moved past `.new`.
  public func beginThinking() {
    guard status == .new else { return }
    status = .thinking
  }

  /// Adds a delta to the reply, for clients that stream only new text.
  /// Ignored once the turn is finished.
  /// - Parameter delta: the next piece of the reply, in order.
  public func appendReply(_ delta: String) {
    guard !isFinished else { return }
    agentResponse += delta
    status = .replying
  }

  /// Replaces the reply with the full text so far, for clients that stream
  /// cumulative snapshots. Ignored once the turn is finished.
  /// - Parameter text: the complete reply up to this point.
  public func updateReply(_ text: String) {
    guard !isFinished else { return }
    agentResponse = text
    status = .replying
  }

  /// Replaces the summary with the full summary text so far. Always applies,
  /// before or after the reply streams and after `finish`.
  /// - Parameter text: the complete summary up to this point.
  public func updateSummary(_ text: String) {
    agentSummary = text
  }

  /// Marks the reply complete and records the latency. Only the first call
  /// counts; later calls change nothing.
  public func finish() {
    guard !isFinished else { return }
    agentLatency = ContinuousClock.now - startedAt
    status = .finished
  }
}
