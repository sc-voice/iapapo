import SwiftMath
import SwiftUI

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
  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      MathLabelRepresentable(latex: latex, fontSize: fontSize)
        .fixedSize()
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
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
