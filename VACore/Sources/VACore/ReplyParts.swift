/// One piece of an agent reply: prose, or a display formula written between
/// `$$` delimiters.
public enum ReplyPart: Equatable, Sendable {
  /// Text outside display formulas. Keeps its Markdown.
  case prose(String)
  /// The LaTeX inside a `$$…$$` pair, without the delimiters.
  case math(String)
}

/// Splits a reply into prose and display formulas. A `$$` with no closing `$$`
/// stays in the prose. Empty formulas are dropped.
/// - Parameter text: the reply text, possibly with `$$…$$` blocks.
/// - Returns: the parts in order.
public func replyParts(_ text: String) -> [ReplyPart] {
  var parts: [ReplyPart] = []
  var rest = Substring(text)
  while let open = rest.range(of: "$$") {
    let afterOpen = rest[open.upperBound...]
    guard let close = afterOpen.range(of: "$$") else { break }
    let prose = rest[..<open.lowerBound]
    if !prose.isEmpty { parts.append(.prose(String(prose))) }
    let latex = afterOpen[..<close.lowerBound]
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if !latex.isEmpty { parts.append(.math(latex)) }
    rest = afterOpen[close.upperBound...]
  }
  if !rest.isEmpty { parts.append(.prose(String(rest))) }
  return parts
}
