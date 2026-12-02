import Testing
@testable import VACore

@Test func commandBecomesItsName() {
  #expect(InlineLatex.convert("$O(n \\log n)$") == "O(n log n)")
}

@Test func superscriptDigitBecomesUnicode() {
  #expect(InlineLatex.convert("$O(n^2)$") == "O(n²)")
}

@Test func subscriptLetterBecomesUnicode() {
  #expect(InlineLatex.convert("$x_i$") == "xᵢ")
}

@Test func bracedGroupBecomesUnicode() {
  #expect(InlineLatex.convert("$x^{10}$") == "x¹⁰")
}

@Test func unmappableLetterKeepsCaret() {
  #expect(InlineLatex.convert("$x^q$") == "x^q")
  #expect(InlineLatex.convert("$x^{qz}$") == "x^{qz}")
}

@Test func symbolCommandBecomesUnicode() {
  #expect(InlineLatex.convert("$\\pi$") == "π")
}

@Test func proseOutsideSpansIsUnchanged() {
  #expect(InlineLatex
    .convert("Speed is $O(n^2)$ worst case.") == "Speed is O(n²) worst case.")
}

@Test func displayBlockPassesThroughVerbatim() {
  #expect(InlineLatex.convert("a $$x^2$$ b") == "a $$x^2$$ b")
}

@Test func unclosedDollarStaysAsWritten() {
  #expect(InlineLatex.convert("cost $5 and $x") == "cost $5 and $x")
}
