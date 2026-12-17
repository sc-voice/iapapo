import Testing
@testable import VACore

/// Records every output event it is asked to perform, and streams each one to
/// `outputs` as it arrives. The stream buffers, so a test can await outputs
/// without any timing assumption.
private actor RecordingActor: VAActor {
  let outputs: AsyncStream<VAEvent>
  private let continuation: AsyncStream<VAEvent>.Continuation

  init() {
    (outputs, continuation) = AsyncStream.makeStream(of: VAEvent.self)
  }

  func perform(_ event: VAEvent) {
    continuation.yield(event)
  }
}

/// The nouns of `events`, in order.
private func nouns(_ events: [VAEvent]) -> [VANoun] {
  events.map(\.noun)
}

@MainActor
@Test func wakeWordAcknowledgesAndListens() {
  let agent = VAAgent(actors: [])
  #expect(nouns(agent.react(to: VAEvent(action: .enable, noun: .voiceAgent)))
    == [.agentEnabled])
  // The listen timeout reaches idle by set, so the test does the same.
  _ = agent.react(to: VAEvent(
    action: .set,
    noun: .voiceAgentState,
    value: VAState.idle.rawValue,
  ))
  #expect(agent.state == .idle)
  #expect(nouns(agent.react(to: .sensed(.wakeup))) == [.wakeWordHeard, .wakeup])
  #expect(agent.state == .listening)
}

@MainActor
@Test func enableWithoutMicGoesToIdle() {
  let agent = VAAgent(actors: [])
  #expect(agent.react(to: VAEvent(
    action: .set,
    noun: .micAvailable,
    value: "false",
  )).isEmpty)
  #expect(nouns(agent.react(to: VAEvent(action: .enable, noun: .voiceAgent)))
    == [.agentEnabled])
  #expect(agent.state == .idle)
}

@MainActor
@Test func inactiveAgentIgnoresWakeWord() {
  let agent = VAAgent(actors: [])
  #expect(agent.react(to: .sensed(.wakeup)).isEmpty)
  #expect(agent.state == .inactive)
}

@MainActor
@Test func agentIgnoresItsOwnOutput() {
  let agent = VAAgent(actors: [])
  #expect(agent.react(to: .done(.wakeup)).isEmpty)
  #expect(agent.state == .inactive)
}

@MainActor
@Test func setEntersNamedStateWithItsNotification() {
  let agent = VAAgent(actors: [])
  let outputs = agent.react(to: VAEvent(
    action: .set,
    noun: .voiceAgentState,
    value: VAState.listening.rawValue,
  ))
  #expect(nouns(outputs) == [.listeningStarted])
  #expect(agent.state == .listening)
}

@MainActor
@Test func setToCurrentStateIsSilent() {
  let agent = VAAgent(actors: [])
  let outputs = agent.react(to: VAEvent(
    action: .set,
    noun: .voiceAgentState,
    value: VAState.inactive.rawValue,
  ))
  #expect(outputs.isEmpty)
  #expect(agent.state == .inactive)
}

@MainActor
@Test func notifyPassesThroughUnchanged() {
  let agent = VAAgent(actors: [])
  let event = VAEvent(action: .notify, noun: .requestFailed)
  #expect(nouns(agent.react(to: event)) == [.requestFailed])
}

@MainActor
@Test func sendPerformsOutputOnEveryActorInOrder() async {
  let first = RecordingActor()
  let second = RecordingActor()
  let agent = VAAgent(actors: [first, second])
  agent.send(VAEvent(action: .enable, noun: .voiceAgent))
  agent.send(.sensed(.wakeup))
  // Enable gives agentEnabled and leaves the agent idle. The wake word gives
  // wakeWordHeard, then the acknowledgement wakeup. Each actor's stream waits
  // for exactly three outputs; no wall-clock deadline is involved.
  var firstOutputs: [VAEvent] = []
  for await event in first.outputs.prefix(3) {
    firstOutputs.append(event)
  }
  var secondOutputs: [VAEvent] = []
  for await event in second.outputs.prefix(3) {
    secondOutputs.append(event)
  }
  let firstNouns = nouns(firstOutputs)
  let secondNouns = nouns(secondOutputs)
  #expect(firstNouns == [.agentEnabled, .wakeWordHeard, .wakeup])
  #expect(secondNouns == [.agentEnabled, .wakeWordHeard, .wakeup])
  #expect(agent.state == .listening)
}
