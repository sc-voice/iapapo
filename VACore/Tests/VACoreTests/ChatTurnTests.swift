import Testing
@testable import VACore

@MainActor
@Test func chatTurnStartsEmptyAndUnfinished() {
  let turn = ChatTurn(userPrompt: "hello")
  #expect(turn.userPrompt == "hello")
  #expect(turn.agentResponse == "")
  #expect(turn.agentSummary == nil)
  #expect(turn.agentLatency == nil)
  #expect(!turn.isFinished)
}

@MainActor
@Test func appendReplyAccumulatesDeltasInOrder() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.appendReply("Hel")
  turn.appendReply("lo")
  turn.appendReply("!")
  #expect(turn.agentResponse == "Hello!")
}

@MainActor
@Test func updateReplyReplacesTextWithSnapshots() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.updateReply("Hel")
  turn.updateReply("Hello")
  turn.updateReply("Hello there")
  #expect(turn.agentResponse == "Hello there")
}

@MainActor
@Test func finishRecordsLatencyAndKeepsFirstOnRepeat() throws {
  let turn = ChatTurn(userPrompt: "hi")
  turn.finish()
  #expect(turn.isFinished)
  let first = try #require(turn.agentLatency)
  #expect(first >= .zero)
  turn.finish()
  #expect(turn.agentLatency == first)
}

@MainActor
@Test func replyUpdatesAreIgnoredAfterFinish() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.appendReply("done")
  turn.finish()
  turn.appendReply(" late")
  turn.updateReply("replaced")
  #expect(turn.agentResponse == "done")
}

@MainActor
@Test func summaryFallsBackToReplyUntilSet() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.updateReply("full reply")
  #expect(turn.summary == "full reply")
  turn.updateSummary("short")
  #expect(turn.agentSummary == "short")
  #expect(turn.summary == "short")
}

@MainActor
@Test func updateSummaryAppliesBeforeAndAfterFinish() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.updateSummary("early")
  #expect(turn.summary == "early")
  turn.finish()
  turn.updateSummary("late")
  #expect(turn.summary == "late")
}

@MainActor
@Test func chatTurnIdIsTheGivenZUID() {
  let id = ZUID.create(millis: 1_794_182_400_000, sequence: 1, signature: 1)
  let turn = ChatTurn(id: id, userPrompt: "hi")
  #expect(turn.id == id)
}

@MainActor
@Test func statusMovesThroughThinkingReplyingFinished() {
  let turn = ChatTurn(userPrompt: "hi")
  #expect(turn.status == .new)
  turn.beginThinking()
  #expect(turn.status == .thinking)
  turn.appendReply("a")
  #expect(turn.status == .replying)
  turn.updateReply("ab")
  #expect(turn.status == .replying)
  turn.finish()
  #expect(turn.status == .finished)
}

@MainActor
@Test func beginThinkingDoesNothingAfterReplyStarts() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.appendReply("a")
  turn.beginThinking()
  #expect(turn.status == .replying)
}

@MainActor
@Test func summaryDoesNotChangeStatus() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.beginThinking()
  turn.updateSummary("short")
  #expect(turn.status == .thinking)
}

@MainActor
@Test func appendThoughtAccumulatesDeltasInOrder() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.appendThought("Let me")
  turn.appendThought(" think")
  turn.appendThought(".")
  #expect(turn.agentThought == "Let me think.")
}

@MainActor
@Test func thoughtUpdatesAreIgnoredAfterFinish() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.appendThought("done")
  turn.finish()
  turn.appendThought(" late")
  #expect(turn.agentThought == "done")
}

@MainActor
@Test func thoughtDoesNotChangeStatus() {
  let turn = ChatTurn(userPrompt: "hi")
  turn.beginThinking()
  turn.appendThought("reasoning")
  #expect(turn.status == .thinking)
}

@MainActor
@Test func markTruncatedSetsFlag() {
  let turn = ChatTurn(userPrompt: "hi")
  #expect(!turn.truncated)
  turn.markTruncated()
  #expect(turn.truncated)
}
