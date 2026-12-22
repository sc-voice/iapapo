import Foundation
import Testing
@testable import VACore

@Test func firstNonEmptyReasoningFieldWins() throws {
  var parser = SSEStreamParser()
  let events = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"first\",\"reasoning\":\"second\",\"reasoning_text\":\"third\"}}]}")
  #expect(events == [.reasoning("first")])
}

@Test func reasoningFallsBackToReasoningText() throws {
  var parser = SSEStreamParser()
  let events = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"reasoning_text\":\"think\"}}]}")
  #expect(events == [.reasoning("think")])
}

@Test func emptyReasoningFieldsAreSkipped() throws {
  var parser = SSEStreamParser()
  let events = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"\",\"reasoning_text\":\"think\"}}]}")
  #expect(events == [.reasoning("think")])
}

@Test func reasoningPrecedesTextInSameChunk() throws {
  var parser = SSEStreamParser()
  let events = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"think\",\"content\":\"reply\"}}]}")
  #expect(events == [.reasoning("think"), .text("reply")])
}

@Test func textDeltasPassThroughInOrder() throws {
  var parser = SSEStreamParser()
  let first = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"content\":\"The capital of \"}}]}")
  let second = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"content\":\"France is Paris.\"}}]}")
  #expect(first == [.text("The capital of ")])
  #expect(second == [.text("France is Paris.")])
}

@Test func emptyContentDeltaYieldsNothing() throws {
  var parser = SSEStreamParser()
  let events = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"content\":\"\"}}]}")
  #expect(events == [])
}

@Test func doneEmittedOnceWithFinishReason() throws {
  var parser = SSEStreamParser()
  _ = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}")
  let done = try parser.events(forLine: "data: [DONE]")
  #expect(done == [.done(finishReason: "length")])
  #expect(parser.finish() == [])
}

@Test func finishEmitsDoneWhenStreamEndsWithoutDone() throws {
  var parser = SSEStreamParser()
  _ = try parser.events(forLine:
    "data: {\"choices\":[{\"delta\":{\"content\":\"reply\"},\"finish_reason\":\"stop\"}]}")
  let done = parser.finish()
  #expect(done == [.done(finishReason: "stop")])
}

@Test func nonDataLinesAreIgnored() throws {
  var parser = SSEStreamParser()
  #expect(try parser.events(forLine: "event: message") == [])
  #expect(try parser.events(forLine: ": comment") == [])
  #expect(try parser.events(forLine: "") == [])
  #expect(try parser.events(forLine: "id: 123") == [])
}

@Test func malformedDataPayloadThrows() {
  var parser = SSEStreamParser()
  #expect(throws: LLMClientError.malformedResponse) {
    _ = try parser.events(forLine: "data: not json")
  }
}
