import Testing
@testable import VACore

@Test func replyWithoutFormulaIsOneProsePart() {
  #expect(replyParts("just text") == [.prose("just text")])
}

@Test func formulaBetweenProseSplitsIntoThreeParts() {
  let parts = replyParts("Before $$\\sqrt{\\pi}$$ after")
  #expect(parts == [.prose("Before "), .math("\\sqrt{\\pi}"), .prose(" after")])
}

@Test func twoFormulasInOrder() {
  let parts = replyParts("$$a$$ and $$b$$")
  #expect(parts == [.math("a"), .prose(" and "), .math("b")])
}

@Test func unclosedDelimiterStaysProse() {
  #expect(replyParts("cost $$ here") == [.prose("cost $$ here")])
}

@Test func emptyFormulaIsDropped() {
  #expect(replyParts("a $$  $$ b") == [.prose("a "), .prose(" b")])
}
