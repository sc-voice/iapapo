import Testing
@testable import VACore

/// Records every output event it is asked to perform.
private actor RecordingActor: VAActor {
  private(set) var performed: [VAEvent] = []

  func perform(_ event: VAEvent) {
    performed.append(event)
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
  // wakeWordHeard, then the acknowledgement wakeup.
  // Bounded at 1 s, so a missing output fails here instead of waiting out the
  // 60 s listen timeout.
  let deadline = ContinuousClock.now.advanced(by: .seconds(1))
  while await first.performed.count < 3 && ContinuousClock.now < deadline {
    await Task.yield()
  }
  let firstNouns = await nouns(first.performed)
  let secondNouns = await nouns(second.performed)
  if firstNouns.count < 3 || secondNouns.count < 3 {
    // Debug: which outputs arrived before the timeout, and the agent state.
    Issue
      .record(
        "timed out after 1 s: first=\(firstNouns) second=\(secondNouns) state=\(agent.state)",
      )
    return
  }
  #expect(firstNouns == [.agentEnabled, .wakeWordHeard, .wakeup])
  #expect(secondNouns == [.agentEnabled, .wakeWordHeard, .wakeup])
  #expect(agent.state == .listening)
}
