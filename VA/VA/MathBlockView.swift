import SwiftMath
import SwiftUI

/// Renders one display-mode LaTeX formula with SwiftMath. Sizes to the formula
/// and follows light and dark mode.
struct MathBlockView: View {
  let latex: String

  var body: some View {
    MathLabelRepresentable(latex: latex)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#if canImport(UIKit)
  import UIKit

  private struct MathLabelRepresentable: UIViewRepresentable {
    let latex: String

    func makeUIView(context _: Context) -> MTMathUILabel {
      let label = MTMathUILabel(frame: .zero)
      label.labelMode = .display
      label.fontSize = 20
      label.textColor = .label
      label.textAlignment = .left
      label.latex = latex
      return label
    }

    func updateUIView(_ label: MTMathUILabel, context _: Context) {
      label.latex = latex
    }
  }
#else
  import AppKit

  private struct MathLabelRepresentable: NSViewRepresentable {
    let latex: String

    func makeNSView(context _: Context) -> MTMathUILabel {
      let label = MTMathUILabel(frame: .zero)
      label.labelMode = .display
      label.fontSize = 20
      label.textColor = .labelColor
      label.textAlignment = .left
      label.latex = latex
      return label
    }

    func updateNSView(_ label: MTMathUILabel, context _: Context) {
      label.latex = latex
    }
  }
#endif
