import MarkdownUI
import SwiftUI
import VACore

/// Shows one chat turn as three fields: the user's prompt, the agent's summary,
/// and the agent's reply. Each field toggles on tap between one truncated
/// line and its full text. The summary field appears only once a summary
/// exists,
/// and starts expanded.
struct ChatTurnView: View {
  let turn: ChatTurn
  @State private var promptExpanded = false
  @State private var replyExpanded = false
  @State private var summaryExpanded = true

  /// Share of the container's height the turn may use before it scrolls.
  static let maxHeightFraction = 0.6

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        ChatFieldView(
          label: "You",
          text: turn.userPrompt,
          expanded: $promptExpanded,
        )
        if let summary = turn.agentSummary {
          ChatFieldView(
            label: "Summary",
            text: summary,
            expanded: $summaryExpanded,
          )
        }
        ChatFieldView(
          label: "Agent",
          text: turn.agentResponse,
          expanded: $replyExpanded,
          rich: true,
        )
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .containerRelativeFrame(.vertical) { height, _ in
      height * Self.maxHeightFraction
    }
  }
}

/// One labeled field that toggles between a single truncated line and full
/// text.
/// With `rich`, the text is Markdown on the compact line, and expands to
/// Markdown
/// prose with each `$$…$$` formula rendered by SwiftMath.
private struct ChatFieldView: View {
  let label: String
  let text: String
  @Binding var expanded: Bool
  var rich = false

  var body: some View {
    Button {
      expanded.toggle()
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(label)
          .font(.caption)
          .foregroundStyle(.secondary)
        content
          .font(.body.monospaced())
      }
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder private var content: some View {
    if rich, expanded {
      VStack(alignment: .leading, spacing: 6) {
        ForEach(Array(replyParts(text).enumerated()), id: \.offset) { _, part in
          switch part {
          case let .prose(prose):
            Markdown(InlineLatex.convert(prose))
              .markdownTextStyle { FontFamilyVariant(.monospaced) }
          case let .math(latex):
            MathBlockView(latex: latex)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else if rich {
      Text(markdown(InlineLatex.convert(text)))
        .lineLimit(1)
        .truncationMode(.tail)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      Text(text)
        .lineLimit(expanded ? nil : 1)
        .truncationMode(.tail)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Inline Markdown with line breaks kept. Falls back to plain text if parsing
  /// fails.
  private func markdown(_ source: String) -> AttributedString {
    let options = AttributedString
      .MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
      )
    return (try? AttributedString(markdown: source, options: options)) ??
      AttributedString(source)
  }
}
