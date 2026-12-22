import MarkdownUI
import SwiftUI
import VACore

/// Shows one chat turn as four sections behind an icon tab bar: the user's
/// prompt, the agent's summary, the thought stream, and the agent's reply.
/// The turn opens on the reply — the agent's response is the centerpiece — and
/// the reply tab shows `Thinking…` while the turn is in flight. The reply and
/// summary tabs auto-select when a response arrives; the user owns the
/// selection after that, and can always show the Thought tab. Errors land on
/// the reply tab. Text is selectable and copyable; display formulas render as
/// SwiftMath blocks.
struct ChatTurnView: View {
  let turn: ChatTurn
  @Binding var section: Section
  #if canImport(UIKit)
  // Read the environment so the whole turn re-renders when the text size changes.
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  #endif

  @AppStorage(TextMetrics.zoomKey) private var zoom = 1.0

  /// The body size after zoom. Reading it in `body` makes the turn re-render
  /// when the system or zoom size changes.
  private var proseSize: CGFloat {
    TextMetrics.zoomed(TextMetrics.bodyPointSize, zoom)
  }

  enum Section: Hashable, CaseIterable {
    case prompt
    case thought
    case reply

    var icon: String {
      switch self {
      case .prompt: "person.bubble.fill"
      case .thought: "ellipsis.bubble"
      case .reply: "text.document.fill"
      }
    }

    var label: String {
      switch self {
      case .prompt: "Prompt"
      case .thought: "Thought"
      case .reply: "Agent"
      }
    }
  }

  /// Share of the container's height the turn may use before it scrolls.
  static let maxHeightFraction = 0.6

  var body: some View {
    #if canImport(UIKit)
    _ = dynamicTypeSize
    #endif
    return TabView(selection: Binding(
      get: { section },
      set: { new in
        VALogger.log.info("DEBUG tab selection set to \(new)")
        section = new
      }
    )) {
      promptTab
        .tabItem { Label(Section.prompt.label, systemImage: Section.prompt.icon) }
        .tag(Section.prompt)
      thoughtTab
        .tabItem { Label(Section.thought.label, systemImage: Section.thought.icon) }
        .tag(Section.thought)
      replyTab
        .tabItem { Label(Section.reply.label, systemImage: Section.reply.icon) }
        .tag(Section.reply)
    }
    .labelStyle(.iconOnly)
    // Keep the scroll bar visible when the tab content scrolls, rather than
    // letting it fade with the system's "when scrolling" default.
    .scrollIndicators(.visible)
    .containerRelativeFrame(.vertical) { height, _ in
      height * Self.maxHeightFraction
    }
  }

  /// The prompt, with the summary below it. Both are flush left.
  private var promptTab: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: TextMetrics.zoomed(12, zoom)) {
        Text(turn.userPrompt)
          .vaStyle(.content)
          .textSelection(.enabled)
        summaryText
        if !turn.agentResponse.isEmpty {
          Button {
            section = .reply
          } label: {
            Label("Agent", systemImage: Section.reply.icon)
          }
          .buttonStyle(.bordered)
        }
        // The thought tail shows only until the reply button appears.
        if !turn.agentThought.isEmpty, turn.agentResponse.isEmpty {
          Text(thoughtTail)
            .vaStyle(.content)
            .foregroundStyle(.secondary)
            .opacity(0.5)
            .textSelection(.enabled)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
    }
  }

  /// The last 100 characters of the thought, with an ellipsis when cut.
  private var thoughtTail: String {
    let thought = turn.agentThought
    guard thought.count > 100 else { return thought }
    return "…" + thought.suffix(100)
  }

  /// The agent's summary, or a placeholder until it arrives.
  private var summaryText: some View {
    Text(turn.agentSummary ?? "No summary yet.")
      .vaStyle(.content)
      .foregroundStyle(turn.agentSummary == nil ? .secondary : .primary)
      .textSelection(.enabled)
  }

  /// The thought. Each change scrolls a marker at the end into view, so the
  /// newest text stays visible as it streams.
  private var thoughtTab: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          Text(turn.agentThought.isEmpty ? "No thought yet." : turn.agentThought)
            .vaStyle(.content)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
          Color.clear
            .frame(height: 1)
            .id("thoughtEnd")
        }
        .padding()
      }
      .onChange(of: turn.agentThought) { _, _ in
        proxy.scrollTo("thoughtEnd", anchor: .bottom)
      }
    }
  }

  private var replyTab: some View {
    ScrollView {
          if turn.status == .thinking, turn.agentResponse.isEmpty {
            Text("Thinking…")
              .vaStyle(.content)
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
              .padding()
          } else if turn.agentResponse.hasPrefix("Error:") {
            Text(turn.agentResponse)
              .vaStyle(.content)
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
              .padding()
          } else {
            VStack(alignment: .leading, spacing: TextMetrics.zoomed(6, zoom)) {
              ForEach(Array(replyParts(turn.agentResponse).enumerated()), id: \.offset) { _, part in
                switch part {
                case let .prose(prose):
                  Markdown(InlineLatex.convert(prose))
                    .markdownTextStyle {
                      FontSize(proseSize)
                    }
                    .id(proseSize)
                case let .math(latex):
                  MathBlockView(latex: latex)
                }
              }
              if turn.truncated {
                Text("Truncated — the reply hit the token limit.")
                  .vaStyle(.meta)
                  .foregroundStyle(.secondary)
                  .textSelection(.enabled)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .padding()
          }
        }
      .scrollIndicators(.visible)
  }
}
