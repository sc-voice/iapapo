import SwiftUI

/// Text metrics that scale with the user's Dynamic Type setting.
///
/// Both the reply prose (via `MarkdownUI`) and the math block read from this,
/// so the whole turn scales together.
enum TextMetrics {
  /// `UserDefaults` key for the zoom factor, changed with Cmd+, Cmd−, and Cmd0.
  static let zoomKey = "textZoom"

  /// Allowed zoom factors. Each Cmd+ or Cmd− step changes the zoom by `zoomStep`.
  static let zoomRange: ClosedRange<Double> = 0.8 ... 2.0
  static let zoomStep = 0.1

  /// Multiplies a system point size by the zoom factor. Zoom composes with the
  /// system size, so Dynamic Type still applies underneath it.
  /// - Parameters:
  ///   - points: the system point size, such as `bodyPointSize`.
  ///   - zoom: the user's zoom factor.
  static func zoomed(_ points: CGFloat, _ zoom: Double) -> CGFloat {
    points * CGFloat(zoom)
  }

  /// Body point size, scaled by the user's text-size setting.
  ///
/// On macOS the system text size is fixed, so this is the medium default.
  static var bodyPointSize: CGFloat {
    #if canImport(UIKit)
    UIFont.preferredFont(forTextStyle: .body).pointSize
    #else
    17
    #endif
  }

  /// Display-math point size: 20pt at the medium size, scaling with text size.
  static var displayMathPointSize: CGFloat {
    bodyPointSize * (20.0 / 17.0)
  }
}
