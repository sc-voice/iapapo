import Foundation

/// Converts inline LaTeX (`$…$` spans) into plain Unicode text, for a Markdown
/// processor to display. Text outside the spans, and `$$…$$` blocks, pass
/// through unchanged.
///
/// - `^x` and `_x` (one character, or a `{…}` group) become Unicode
/// superscripts and
///   subscripts when every character has one. Otherwise the token stays as
/// written, so `x^q` stays `x^q`.
/// - `\name` becomes its Unicode symbol when one is listed, otherwise its name
/// (`\log` becomes `log`).
public enum InlineLatex {
  /// Converts every `$…$` span in `text`.
  /// - Parameter text: a reply, possibly with inline LaTeX.
  /// - Returns: the same text with each inline span converted. An unclosed `$`
  /// stays as written.
  public static func convert(_ text: String) -> String {
    var output = ""
    var rest = Substring(text)
    while let dollar = rest.firstIndex(of: "$") {
      output += rest[..<dollar]
      let afterDollar = rest.index(after: dollar)
      if afterDollar < rest.endIndex, rest[afterDollar] == "$" {
        // `$$…$$` block: copied verbatim.
        let blockStart = rest.index(after: afterDollar)
        guard let close = rest[blockStart...].range(of: "$$") else {
          output += rest[dollar...]
          return output
        }
        output += rest[dollar ..< close.upperBound]
        rest = rest[close.upperBound...]
        continue
      }
      // A `$` before a space or digit is currency, not the start of a formula.
      if afterDollar < rest.endIndex,
         rest[afterDollar].isWhitespace || rest[afterDollar].isNumber
      {
        output += "$"
        rest = rest[afterDollar...]
        continue
      }
      guard let close = rest[afterDollar...].firstIndex(of: "$") else {
        output += rest[dollar...]
        return output
      }
      output += convertSpan(rest[afterDollar ..< close])
      rest = rest[rest.index(after: close)...]
    }
    output += rest
    return output
  }

  /// Converts the inside of one `$…$` span.
  /// - Parameter span: the LaTeX between the dollar signs.
  /// - Returns: the Unicode text for the span.
  static func convertSpan(_ span: Substring) -> String {
    let chars = Array(span)
    var output = ""
    var index = 0
    while index < chars.count {
      let char = chars[index]
      if char == "\\" {
        var end = index + 1
        while end < chars.count, chars[end].isLetter {
          end += 1
        }
        let name = String(chars[(index + 1) ..< end])
        if name.isEmpty {
          output.append(char)
          index += 1
        } else {
          output += symbols[name] ?? name
          index = end
        }
      } else if char == "^" || char == "_" {
        guard let script = scriptToken(chars, from: index + 1) else {
          output.append(char)
          index += 1
          continue
        }
        let mapped = char == "^" ? mapAll(script.body, superscripts) : mapAll(
          script.body,
          subscripts,
        )
        output += mapped ?? String(char) + script.raw
        index = script.next
      } else {
        output.append(char)
        index += 1
      }
    }
    return output
  }

  /// The argument of a `^` or `_`: one character, or the contents of a `{…}`
  /// group.
  /// - Parameters:
  ///   - chars: the span's characters.
  ///   - start: the index just after the `^` or `_`.
  /// - Returns: the body, the text as written, and the index after it. Nil at
  /// the end of the span.
  private static func scriptToken(_ chars: [Character],
                                  from start: Int) -> (
    body: String,
    raw: String,
    next: Int,
  )? {
    guard start < chars.count else { return nil }
    if chars[start] == "{" {
      guard let close = chars[start...].firstIndex(of: "}") else { return nil }
      let body = String(chars[(start + 1) ..< close])
      return (body, "{\(body)}", close + 1)
    }
    let body = String(chars[start])
    return (body, body, start + 1)
  }

  /// Maps every character through `table`. Nil when any character has no
  /// mapping.
  private static func mapAll(_ body: String,
                             _ table: [Character: Character]) -> String?
  {
    var result = ""
    for char in body {
      guard let mapped = table[char] else { return nil }
      result.append(mapped)
    }
    return result
  }

  /// Unicode superscripts for digits, signs, parentheses, and the letters
  /// Unicode provides. No `q`.
  private static let superscripts: [Character: Character] = [
    "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
    "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
    "a": "ᵃ", "b": "ᵇ", "c": "ᶜ", "d": "ᵈ", "e": "ᵉ", "f": "ᶠ", "g": "ᵍ",
    "h": "ʰ",
    "i": "ⁱ", "j": "ʲ", "k": "ᵏ", "l": "ˡ", "m": "ᵐ", "n": "ⁿ", "o": "ᵒ",
    "p": "ᵖ",
    "r": "ʳ", "s": "ˢ", "t": "ᵗ", "u": "ᵘ", "v": "ᵛ", "w": "ʷ", "x": "ˣ",
    "y": "ʸ",
    "z": "ᶻ",
  ]

  /// Unicode subscripts for digits, signs, parentheses, and the letters Unicode
  /// provides. No most letters.
  private static let subscripts: [Character: Character] = [
    "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
    "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
    "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "l": "ₗ",
    "m": "ₘ",
    "n": "ₙ", "o": "ₒ", "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ",
    "v": "ᵥ",
    "x": "ₓ",
  ]

  /// Unicode for the LaTeX commands the app expects. Other commands show their
  /// name.
  private static let symbols: [String: String] = [
    "pi": "π", "theta": "θ", "lambda": "λ", "mu": "μ", "sigma": "σ",
    "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
    "cdot": "·", "times": "×", "pm": "±", "infty": "∞",
    "leq": "≤", "geq": "≥", "neq": "≠", "approx": "≈",
    "rightarrow": "→", "leftarrow": "←", "sum": "∑",
  ]
}
