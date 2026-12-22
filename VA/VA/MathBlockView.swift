import SwiftMath
import SwiftUI
import VACore

/// Renders one display-mode LaTeX formula with SwiftMath. Sizes to the formula
/// and follows light and dark mode. The font size scales with the user's Dynamic Type setting.
struct MathBlockView: View {
  let latex: String
  #if canImport(UIKit)
  // Read the environment so this view re-renders when the text size changes.
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  #endif

  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0

  private var fontSize: CGFloat {
    #if canImport(UIKit)
    _ = dynamicTypeSize
    #endif
    return TextMetrics.zoomed(TextMetrics.displayMathPointSize, zoom)
  }

  /// A formula wider than the column scrolls sideways in its own row, so it
  /// does not widen the reply and clip both edges.
  /// The LaTeX SwiftMath can parse. SwiftMath has no `\substack` and no `\dots`:
  /// under a subscript `\substack{a\\ b}` becomes `{a,\ b}`, and `\dots` becomes
  /// `\ldots`. Both render the same.
  private var renderableLatex: String {
    var source = latex
    if source.contains("\\substack") {
      source = source
        .replacingOccurrences(of: "\\substack", with: "")
        .replacingOccurrences(of: "\\\\", with: ",\\ ")
    }
    return source.replacingOccurrences(
      of: "\\\\dots(?![A-Za-z])",
      with: "\\\\ldots",
      options: .regularExpression,
    )
  }

  /// The LaTeX parse error, or nil when the formula parses.
  private var parseError: NSError? {
    var error: NSError?
    _ = MTMathListBuilder.build(fromString: renderableLatex, error: &error)
    return error
  }

  var body: some View {
    Group {
      if let error = parseError {
        badLatex(error)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          MathLabelRepresentable(latex: renderableLatex, fontSize: fontSize)
            .fixedSize()
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, TextMetrics.zoomed(6, zoom))
    .frame(maxWidth: .infinity, alignment: .leading)
    .task(id: latex) {
      if let error = parseError {
        VALogger.log.error("LaTeX error: \(error.localizedDescription) in: \(latex)")
      }
    }
  }

  /// Shows a formula that failed to parse: the error, then the LaTeX source in
  /// a code block, so the reader sees what was meant.
  private func badLatex(_ error: NSError) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("LaTeX error: \(error.localizedDescription)")
        .vaStyle(.note)
        .foregroundStyle(.red)
      Text(latex)
        .vaStyle(.mono)
        .textSelection(.enabled)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }
  }
}

#if canImport(UIKit)
  import UIKit

  private struct MathLabelRepresentable: UIViewRepresentable {
    let latex: String
    let fontSize: CGFloat

    func makeUIView(context _: Context) -> MTMathUILabel {
      let label = MTMathUILabel(frame: .zero)
      label.labelMode = .display
      label.fontSize = fontSize
      label.textColor = .label
      label.textAlignment = .left
      label.latex = latex
      return label
    }

    func updateUIView(_ label: MTMathUILabel, context _: Context) {
      label.fontSize = fontSize
      label.latex = latex
    }
  }
#else
  import AppKit

  private struct MathLabelRepresentable: NSViewRepresentable {
    let latex: String
    let fontSize: CGFloat

    func makeNSView(context _: Context) -> MTMathUILabel {
      let label = MTMathUILabel(frame: .zero)
      label.labelMode = .display
      label.fontSize = fontSize
      label.textColor = .labelColor
      label.textAlignment = .left
      label.latex = latex
      return label
    }

    func updateNSView(_ label: MTMathUILabel, context _: Context) {
      label.fontSize = fontSize
      label.latex = latex
    }
  }
#endif
