import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The app's text styles. Each role names what a piece of text is for, maps to
/// a system text style, and scales with the user's zoom. Color themes can join
/// here later.
enum VAStyle {
  /// What a piece of text is for.
  enum Role {
    /// Reply and prompt text.
    case content
    /// Monospaced reply, prompt, and thought text.
    case mono
    /// Section and row labels.
    case heading
    /// Screen titles.
    case title
    /// Subheads in the content panels.
    case subtitle
    /// Footnotes, such as settings notes.
    case note
    /// Metadata, hints, and attribution.
    case meta
    /// Monospaced metadata, such as code-like values.
    case monoMeta
    /// A fixed-size glyph, such as an SF Symbol. Scales with zoom only.
    case icon(CGFloat)
  }

  /// The system text style a role follows, or nil for a fixed-size icon.
  static func textStyle(_ role: Role) -> Font.TextStyle? {
    switch role {
    case .content, .mono: .body
    case .heading: .headline
    case .title: .title
    case .subtitle: .title3
    case .note: .footnote
    case .meta, .monoMeta: .caption
    case .icon: nil
    }
  }

  /// Point size before zoom: the system size on iOS, which follows Dynamic
  /// Type. macOS has no Dynamic Type, so it uses the default large sizes.
  static func basePoints(_ role: Role) -> CGFloat {
    guard let style = textStyle(role) else {
      if case let .icon(points) = role { return points }
      return 17
    }
    #if canImport(UIKit)
    return UIFont.preferredFont(forTextStyle: uiStyle(style)).pointSize
    #else
    switch style {
    case .title: return 28
    case .title3: return 20
    case .footnote: return 13
    case .caption: return 12
    default: return 17
    }
    #endif
  }

  #if canImport(UIKit)
  private static func uiStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
    switch style {
    case .title: .title1
    case .title3: .title3
    case .headline: .headline
    case .footnote: .footnote
    case .caption: .caption1
    default: .body
    }
  }
  #endif
}

/// Applies a `VAStyle` role at the user's zoom. Reads the zoom from
/// `@AppStorage` and the Dynamic Type size from the environment, so the text
/// re-renders when either changes.
struct VAStyleModifier: ViewModifier {
  let role: VAStyle.Role
  let weight: Font.Weight?
  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0
  #if canImport(UIKit)
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  #endif

  func body(content: Content) -> some View {
    #if canImport(UIKit)
    _ = dynamicTypeSize
    #endif
    return content.font(font)
  }

  private var font: Font {
    let size = TextMetrics.zoomed(VAStyle.basePoints(role), zoom)
    let design: Font.Design = switch role {
    case .mono, .monoMeta: .monospaced
    default: .default
    }
    let defaultWeight: Font.Weight = role.isHeading ? .semibold : .regular
    return .system(size: size, weight: weight ?? defaultWeight, design: design)
  }
}

extension VAStyle.Role {
  fileprivate var isHeading: Bool {
    if case .heading = self { return true }
    return false
  }
}

extension View {
  /// Styles text for a role at the user's zoom.
  /// - Parameters:
  ///   - role: what the text is for.
  ///   - weight: overrides the role's default weight, such as for a bold icon.
  func vaStyle(_ role: VAStyle.Role, weight: Font.Weight? = nil) -> some View {
    modifier(VAStyleModifier(role: role, weight: weight))
  }
}
