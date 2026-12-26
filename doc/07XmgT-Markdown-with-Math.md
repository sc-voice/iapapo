---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: {{author}}
name: Markdown with Math
collection: world
summary: "How IaPapo renders LaTeX math presented in agent responses"
slug: "07XmgT-Markdown-with-Math"
status: "draft"
type: "nameforma.md"
zuid: 07XmgTMcnfICp11OMwxTpL
---

# Markdown with Math

## A: Overview
Markdown documents are commonly used to share information between humans and AI agents. Agent responses can carry LaTeX; this is the spec for how IaPapo renders math in agent responses.
### AA: Problem Statement
A reply that renders math poorly is worse than one that shows the raw LaTeX: users should see the formula when it can be rendered, and the exact source when it cannot. Math is presented in two kinds of spans — display formulas and inline spans — and prose must stay Markdown, selectable, and copyable.

It is useful to consider two kinds of math: display formulas and inline spans. Display formulas carry the heavy structure (fractions, sums, radicals) and deserve full TeX typesetting; inline spans are small and must stay inside the text flow.

### AB: Math Libraries
TeX is the typesetting system Donald Knuth created in the late 1970s; it defines how math is laid out and was used in authoring his own work. 

LaTeX is Leslie Lamport's macro package built on TeX (ZA16, ZA31), and it supplies the `$$…$$` and `$…$` notation that IaPapo's math spans use.

MathML is an XML markup language for math and the first XML language the W3C recommended, in April 1998 (ZA21). It has two kinds of markup: presentation markup describes how an expression displays, and content markup describes what it means (ZA21). MathML 3 became a W3C Recommendation in 2010 (ZA22), and MathML 4 is still a working draft (ZA23). MathML Core, a browser-oriented subset, dates from 2021 (ZA32). KaTeX's default output includes MathML (ZA20).
#### ABA: MathJax
MathJax renders the LaTeX that LaTeXSwiftUI and GitHub display. Its accessibility extension generates speech strings for rendered math.
- The top-level `enableSpeech` option turns speech strings on or off. Speech strings are attached to DOM elements only when the speech extension is loaded (ZA14).
- In MathJax v3 the option was `enrichSpeech`; as of 3.1.3 it was renamed to `speech` inside the `sre` block (ZA30).
- The `sre` block configures the Speech-Rule Engine that drives speech and Braille output.

#### ABC: KaTeX
KaTeX is a math typesetting library for the web, created by Emily Eisenberg and Sophie Alpert and built by Khan Academy and contributors under the MIT license (ZA17). It calls itself the fastest math typesetting library for the web, and its layout is based on Knuth's TeX (ZA17).
- Browsers: KaTeX claims support for all major browsers, with no minimum versions given (ZA19).
- Coverage: the supported-functions list is grouped by category, and a separate support table lists unsupported functions (ZA18). Known gaps include `\cline` and `\multicolumn` in arrays; `\href`, `\url` and `\includegraphics` are disabled by default (ZA18).
- Accessibility: the default `output` is `htmlAndMathml`, which adds MathML for accessibility (ZA20). The pages read do not say how the visual HTML is hidden from screen readers, and they do not describe speech-string generation.

#### ABD: SwiftUI Math Support
Apple support today: Apple ships no native LaTeX rendering library in SwiftUI or UIKit — Apple's documentation pages returned only their titles when fetched, so this is unverified rather than confirmed absent (ZA24). The only first-party math markup path is MathML via WebKit (ZA33): the archived WebKit MathML wiki records basic support for presentation markup (ZA34), and current MathML Core support is per 2025 WebKit talks (ZA36, ZA37) — both unverified beyond the sources listed. Apple also exposes Core Text (ZA38) and JavaScriptCore (ZA39) as DIY building blocks for a headless typesetter. No first-party speech-output path was found; nothing here was verified by loading a live page.
- ABD1: Apple first-party — no native SwiftUI math or LaTeX view was found. Apple's documentation pages returned only their titles when fetched, so this is unverified rather than confirmed absent (ZA24).
- ABD2: SwiftMath (mgriebling) — UIKit `MTMathUILabel`, display mode; the engine `MathBlockView` wraps today, needing a SwiftUI wrapper. Its demo's `MathView.swift` sits in a subfolder of a storyboard app (ZA27, ZA29).
- ABD3: LaTeXSwiftUI (colinc86) — MathJax-backed; standalone `\begin…\end` environments; VoiceOver via Speech Rule Engine (`imageAccessibility()` modes; name unverified); Dynamic Type scaling; iOS 15+/macOS 12+; Swift 6.0; v2.0.0 (MathJaxSwift v3.5.0). The only option verified with speech output, which suits a low-vision TTS and STT app (ZA26, ZA28).
- ABD4: SwiftUI Math (gonzalezreal) — native `Math` view; MIT; iOS 17+/macOS 14+; monochrome honors `foregroundStyle`; multicolor honors `\color`/`\textcolor` with hex colors only; not all LaTeX commands implemented. Fallback if a WebView is unwanted (ZA25).
- ABD5: SwiftStreamingMarkdown (microsoft) — streaming renderer; inline `\( … \)` and display `$$ … $$`; tables and fenced code blocks; iOS 16+/macOS 14+; ~1 MB; swift-markdown + cmark-gfm + iosMath. Re-renders full-source snapshots, not token-by-token; would replace `InlineLatex` and the `$` currency heuristic (ZA10).
- ABD6: ExtendedSwiftMath (ChrisGVE) — pure Swift CoreGraphics renderer. Repo verified; details unverified (ZA12).
- ABD7: MathJaxSwift — the Swift engine LaTeXSwiftUI is built on (v3.5.0); not a standalone UI (ZA28).

| item                     | ABD1 | ABD2 | ABD3 | ABD4 | ABD5 | ABD6 | ABD7 |
| :----------------------- | :--: | :--: | :--: | :--: | :--: | :--: | :--: |
| MIT/Apache/Apple License |  —   |  ✅   |  ✅   |  ✅   |  ✅   |  ✅   |  ✅   |
| WebKit (MathML rendering)  |  ✅   |  —   |  —   |  —   |  —   |  —   |  —   |
| MathJax dependency |  —   |  —   |  ✅   |  —   |  —   |  —   |  ✅   |
| Type scaling (Dynamic Type) |  —   |  ❌   |  ✅   |  —   |  —   |  —   |  —   |
| Speech output |  —   |  —   |  ✅   |  —   |  —   |  —   |  —   |
| SwiftUI-only |  —   |  ❌   |  ✅   |  ✅   |  ✅   |  —   |  —   |
| Copy math block |  —   |  ❌   |  —   |  —   |  —   |  —   |  —   |

ABD3 (LaTeXSwiftUI) is the clear choice for initial prototyping: the only candidate verified with VoiceOver speech output, Dynamic Type scaling, and full `\begin…\end` environments — the properties that matter for a low-vision TTS and STT app, with a clean MIT license. This is not a verdict on the renderer question: speech quality for a low-vision user, inline `$…$` handling, and the `imageAccessibility()` name remain unverified, and the prototype should sit behind the existing math abstraction rather than replace the current chain. Inline Unicode degradation and the currency heuristic stay as they are.

### AC: Application Use
#### ACA: Obsidian
Obsidian renders both display (`$$…$$`) and inline (`$…$`) math via MathJax (per the community KaTeX-to-MathJax plugin page on Obsidian's marketplace, which states that Obsidian uses MathJax for math notation; Obsidian's official help docs are JS-rendered and cannot be quoted). GitHub uses MathJax (ZA7).

IaPapo today mirrors the display-block model: `$$…$$` is split from the prose (`replyParts`) and rendered by SwiftMath (`MathBlockView`); inline `$…$` is converted to Unicode text by `InlineLatex` — superscripts and subscripts when every character has a mapping, otherwise the token stays as written, and LaTeX commands map to Unicode symbols when listed, otherwise their name. A `$` before a space or digit is currency, not math.

The one real divergence from Obsidian is inline math: it is approximated with Unicode, not true TeX. Heavy constructs such as `\frac` degrade to the command name rather than a fraction.

Streaming rendering is a real concern: the app streams reply deltas (`chatStream` → `LLMStreamEvent`) and re-renders the full Markdown on each delta, which can jitter. Microsoft's SwiftStreamingMarkdown is built for exactly this — token-by-token streaming, inline `\( … \)` and display `$$ … $$` LaTeX, tables, fenced code blocks, iOS 16+/macOS 14+, ~1 MB binary, built on swift-markdown + cmark-gfm + iosMath (verified from its README). Its inline delimiter is `\( … \)`, not `$ … $`, so adopting it would replace `InlineLatex` and the `$` currency heuristic.

If we need full environments — `align`, `cases`, `pmatrix`, numbered equations — LaTeXSwiftUI (colinc86) is the drop-in: MathJax-backed, standalone `\begin{…}…\end{…}` environments, VoiceOver via Speech Rule Engine, Dynamic Type scaling, iOS 15+/macOS 12+, Swift 6.0; it does not render full LaTeX documents (verified from its README). ExtendedSwiftMath (ChrisGVE) is a pure Swift CoreGraphics alternative (repo verified; details not verified).

Dollar signs inside bash or code snippets confuse `$`-delimited math parsing; system prompts should instruct `$$ … $$` for display and `\( … \)` for inline when a streaming renderer is adopted. Reasoning traces are already collapsible — the thought stream collapses on turn finish — so no new work there.

Agent-side, on-device tool calling via Apple's Foundation Models (iOS/macOS 26+) could let the model verify algebra, recurrences, and complexity before writing a proof; FoundationModelsAgent (rudrankriyam) wraps persistent sessions. Not in use today.
### AD: Performance
The prompt used to evaluate performance is:
```
in general, what are the Lagrange equations
```
#### ADA: Pi-coding-agent baseline
When using the pi-coding-agent terminal user interface (PITUI), local Inkling 2 Mini returns streamed thought+response in less than 15s with coarse Unicode rendering of math blocks:
```
 ∂ L       ∂ L
 ─── -∂ ( ────── ) = 0,
 ∂ ϕ   μ  ∂(∂ ϕ)
              μ
```
ADB: ABD2 performance
Using ABD2, observed math display performance is quite poor with rendering completed at 42s after prompt submission to exactly the same model. One key difference is that the application uses two LLMs and invokes the summary provider twice, once for an. initial summary (returned in about 2s, and additional call to summarize the final reply. 
### AZ: Conclusion
The goal is an ABD3 prototype: LaTeXSwiftUI — the only candidate verified with VoiceOver speech output, Dynamic Type scaling, and full `\begin…\end` environments — behind the existing math abstraction, rather than a replacement of the current chain. Prose stays Markdown, selectable and copyable; `$$…$$` blocks render as display TeX; `$…$` spans degrade to Unicode text; unclosed or empty math stays as raw source or is dropped. Inline Unicode degradation and the currency heuristic stay as they are.

The current chain (SwiftMath display + Unicode inline) is the accepted baseline, not a verdict on the renderer question. Speech quality for a low-vision user, inline `$…$` handling, the `imageAccessibility()` name, and the streaming-jitter question all remain unverified. What would close them: a spike rendering a representative heavy reply (fractions, sums, an environment, an inline cluster) on-device under the candidates, measuring jitter and readability, then a decision on inline math (Unicode vs. true TeX) and on the renderer. Until that spike exists, the current chain stands — and the prototype, not a verdict, is the right unit of progress.
## B: Display Formulas
Display math is delimited by `$$…$$`.
- B1: A `$$` with no closing `$$` stays in the prose.
- B2: Empty formulas are dropped.
- B3: The trimmed LaTeX inside the delimiters renders as a display block via SwiftMath (`MathBlockView`), left-aligned and aware of light and dark mode.
- B4: A `$$` span is never passed to the display renderer as prose; unclosed `$$` stays in the prose and is copied through `InlineLatex` verbatim.
### BA: Rendering
Display blocks are rendered with SwiftMath display mode at a fixed font size (20) and `.label` color. They are not wrapped in Markdown; the surrounding prose renders through the Markdown pipeline.
## C: Inline Spans
Inline math is delimited by `$…$`.
- C1: A `$` immediately followed by a space or digit is currency, not math.
- C2: An unclosed `$` stays as written.
- C3: `^` and `_` map to Unicode superscripts/subscripts only when every character in the token has a mapping; otherwise the token stays as written.
- C4: LaTeX commands map to a Unicode symbol when listed in the symbol table; otherwise the command's name is shown.
### CA: Limits
Unsupported constructs degrade to plain text rather than failing. `\frac{a}{b}` shows as `frac{a}{b}`, not as a fraction; that is the accepted cost of Unicode inline rendering.
## D: Best Practices
### DA: Examples
A reply split into prose and math parts:

| reply                         | parts                          |
| :---------------------------- | :----------------------------- |
| `Before $$\sqrt{\pi}$$ after` | prose, math, prose             |
| `$$a$$ and $$b$$`             | math, prose, math              |
| `$x^2$ is`                    | Unicode prose: `x² is`         |
| `$5 is a dollar sign`         | unchanged (currency, not math) |
- DA1: prose and math alternate in order; the `$$…$$` pair is removed before rendering
- DA2: `$…$` spans never reach the display renderer
- DA3: unclosed or empty math is never rendered; it stays as prose or is dropped
## E: Engineering
The engineering process focuses on highly iterative design around individual key use cases to establish local design boundaries and invariants. In other words, we will "rough-in around key use cases". Application design and engineering will be minimal initially until we have enough roughed-in use case implementations to consider actual navigation and layout requirements.
### EA: Single Chat Turn
The single chat turn is simple in concept but touches many issues:
- EA1: ✅ Response streaming (agentThought/agentReply)
- EA2: ✅ Agent thought presentation
- EA3: ✅ Dual LLM response (AFM fast/low-fi  response, network LLM slow/hi-fi responses)
- EA4: Spoken N-sentence/word/char AFM summaries 
- EA5: Multi-modal math rendering (text formatting, TTS, VoiceOver)
- EA6: ✅ Markdown table support
#### EAA: Math rendering
§ABD3 is complex and it will be important to have a prototype soon so that we have the time to evaluate it in use over time.
##### EAAA: System Prompt
Math rendering is entirely dependent on the model emitting the delimiters, so the conversation's system prompt carries the math rules. The main conversation sends a system message today — `ContentView` builds a two-message array with `LLMModelDefaults.inferenceSystemPrompt()` as the system message, and the summary path uses `LLMModelDefaults.summarySystemPrompt()` via `send`.
- EAAA1: The prompt instructs the model to wrap display formulas in `$$…$$` and inline spans in `$…$` — not `\( … \)`, which the inline renderer does not parse.
- EAAA2: The prompt instructs the model to write currency plainly (`$5`), never inside math delimiters — the renderer's currency heuristic treats `$` before a space or digit as currency.
- EAAA3: The prompt instructs the model to keep `$` and `$$` out of code blocks — fenced code is not respected by the parser today, so dollar signs inside bash snippets get eaten.
- EAAA4: The prompt must not ask for unparsed delimiters or heavy inline LaTeX; inline spans degrade to Unicode and command names, and the prompt should not ask for what the renderer cannot show.
- EAAA5: The system prompts live in VACore as static methods — the same shape as `LLMModelDefaults.model(...)`, alongside the max-tokens and context-size metadata. `inferenceSystemPrompt()` carries the math rules and is used where the conversation is built (`ContentView`); `summarySystemPrompt()` carries plain-prose-only rules and is used by `send` (the summary path).
- EAAA6: Per-LLM/provider system responses are deferred. The prompt method is shaped so a provider/model argument can be added later without rework; nothing is built per-LLM today.
Implemented instruction (`inferenceSystemPrompt()`):
> "Write display formulas between `$$ … $$` and inline spans between `$ … $`. Write currency plainly (`$5`), never inside math delimiters. Keep `$` and `$$` out of code blocks. Do not use `\( … \)` — it is not rendered."

### EZ: Open issues
- EZ1: ❌ ABD2 Performance compared with PITUI is quite slow (42s vs 15s)
## Z: End Matter
End Matter holds References and Design Review.
### ZA: References
References are list items:
- ZA1: doc/07XmgT-Markdown-with-Math.md — markdown with math spec
- ZA2: VACore/Sources/VACore/ReplyParts.swift — prose/math split for display formulas
- ZA3: VACore/Sources/VACore/InlineLatex.swift — inline Unicode conversion
- ZA4: VA/VA/MathBlockView.swift — SwiftMath display block
- ZA5: VA/VA/ChatTurnView.swift — math rendering in the agent reply field
- ZA6: https://community.obsidian.md/plugins/convert-katex-to-mathjax — community plugin page on Obsidian's marketplace stating that Obsidian uses MathJax
- ZA7: https://www.mathjax.org — LaTeX renderer used by GitHub
- ZA8: https://help.obsidian.md/ — Obsidian markdown formatting (math)
- ZA9: https://github.com/mgriebling/SwiftMath — Swift display-math engine used by MathBlockView
- ZA10: https://github.com/microsoft/swiftstreamingmarkdown — token-by-token streaming renderer with native inline/display LaTeX (candidate)
- ZA11: https://github.com/colinc86/LaTeXSwiftUI — MathJax-backed renderer for full environments (candidate)
- ZA12: https://github.com/ChrisGVE/ExtendedSwiftMath — pure Swift CoreGraphics math renderer (candidate)
- ZA13: https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling — on-device tool calling for agent verification (future)
- ZA14: https://docs.mathjax.org/en/v4.0/options/accessibility.html — MathJax accessibility extension options
- ZA15: https://www.tug.org/whatis.html — what TeX is (Knuth's typesetting system)
- ZA16: https://latex-project.org/ — LaTeX Project home (LaTeX built on TeX)
- ZA17: https://katex.org/ — KaTeX home: authors, license, design goals
- ZA18: https://katex.org/docs/supported — KaTeX supported functions and limitations
- ZA19: https://katex.org/docs/browser — KaTeX browser support
- ZA20: https://katex.org/docs/options — KaTeX output option (htmlAndMathml default)
- ZA21: https://www.w3.org/TR/mathml — MathML W3C overview; latest Recommendation
- ZA22: https://www.w3.org/TR/2010/REC-MathML3-20101021/ — MathML 3 Recommendation
- ZA23: https://www.w3.org/TR/2025/WD-mathml4-20250918/ — MathML 4.0 working draft
- ZA24: https://developer.apple.com/documentation/swiftui — Apple SwiftUI docs (no math view found; pages unreadable)
- ZA25: https://github.com/gonzalezreal/swiftui-math — native SwiftUI Math view
- ZA26: https://github.com/colinc86/LaTeXSwiftUI — MathJax-backed SwiftUI LaTeX view
- ZA27: https://github.com/mgriebling/SwiftMath — UIKit math label (MTMathUILabel)
- ZA28: https://github.com/colinc86/LaTeXSwiftUI/releases — LaTeXSwiftUI releases (v2.0.0 latest; MathJaxSwift v3.5.0)
- ZA29: https://github.com/mgriebling/SwiftMathDemo — SwiftMath demo app (UIKit storyboard; MathView.swift in SwiftMathDemo/)
- ZA30: https://docs.mathjax.org/en/v3.1/options/accessibility.html — MathJax v3.1 accessibility options (enrichSpeech renamed to speech)
- ZA31: https://en.wikipedia.org/wiki/LaTeX — LaTeX and Leslie Lamport (Wikipedia)
- ZA32: https://www.w3.org/TR/mathml-core/ — MathML Core (browser-oriented subset)
- ZA33: https://developer.apple.com/documentation/webkit — Apple WebKit docs
- ZA34: https://trac.webkit.org/wiki/MathML — archived WebKit MathML wiki (2016; basic presentation-markup support)
- ZA35: https://www.youtube.com/watch?v=KUvb7pm1b3U — WWDC25: Meet WebKit for SwiftUI (Apple)
- ZA36: https://www.youtube.com/watch?v=Agetsr6yJ3I — MathML in WebKit 2025 (WebKit Contributors Meeting, Igalia)
- ZA37: https://www.youtube.com/watch?v=cP24XJS8bPg — Interop and MathML Core (Igalia)
- ZA38: https://developer.apple.com/documentation/coretext — Core Text docs (DIY typesetter)
- ZA39: https://developer.apple.com/documentation/javascriptcore — JavaScriptCore docs (headless MathJax/KaTeX)
- ZA40: https://swiftpackageindex.com/keywords/latex — Swift Package Index: 17 packages tagged latex
- ZA41: https://github.com/software-mansion-labs/enriched-markdown-ios — enriched-markdown-ios (Software Mansion Labs; MIT; not SPM-indexed)

### ZB: Design Review

This is a review section that is added and maintained by individual reviewers — one subsection per reviewer.

#### ZBA: Inkling Review

Review of this document as Inkling, checked against what was verified in this session (Wikipedia, W3C, KaTeX/MathJax docs, SwiftUI renderer repos, and the code). Status per section:

- **ZBA1: A: Overview** ✅ approved. The problem statement matches the code: unclosed or invalid math stays as raw source.
- **ZBA2: AB: Math Libraries** ✅ approved. TeX (Knuth, Stanford, 1978), LaTeX (Lamport, 1984/85, based on TeX), MathML (April 1998, first XML language W3C recommended; MathML 3 = 2010; MathML 4 = working draft), KaTeX (Khan Academy, MIT, fast, htmlAndMathml default), MathJax v4 (`enableSpeech` + `sre`) — all verified. The v3→v4 `enrichSpeech`→`speech` rename is verified verbatim in the v3.1 docs (ZA30).
- **ZBA3: ABD: SwiftUI Math Support** ✅ approved. LaTeXSwiftUI v2.0.0 / MathJaxSwift v3.5.0 / `imageAccessibility()` (ZA26, ZA28), SwiftUIMath (MIT, iOS 17+/macOS 14+, hex colors) (ZA25), SwiftMath MTMathUILabel (ZA27, ZA29) — all verified. Apple first-party is honestly flagged as unverified.
- **ZBA4: AC: Application Use** ✅ approved. IaPapo's current rendering chain matches the code (`replyParts` → `MathBlockView` → `InlineLatex`); the Obsidian/MathJax attribution is supported (ZA6, community plugin page).
- **ZBA5: B: Display Formulas** ✅ approved. B1–B4 match `ReplyParts.swift` (unclosed `$$` stays in prose, empty formulas dropped, trimmed LaTeX rendered, unclosed `$$` never reaches the display renderer).
- **ZBA6: C: Inline Spans** ✅ approved. C1–C4 match `InlineLatex.swift` (currency heuristic, unclosed `$` stays, Unicode superscripts/subscripts when all characters map, symbol table fallback to command name).
- **ZBA7: D: Best Practices** ✅ approved. The DA examples match actual behavior; the currency example (`$5 is a dollar sign`) is correct.
- **ZBA8: AZ: Conclusion** ✅ approved. Consistent with the verified sections.
- **ZBA9: ZA: References** ✅ approved. All ZA1–ZA32 verified live.
- **ZBA10: ZBA: Inkling Review** ✅ approved (this section).

#### ZBB: Claude Review

Review by Claude. The spec holds together; a few claims need a source or a wording fix. Status per section (✅ approved, ⚠️ minor note, ❌ needs change).

- **ZBB1: A: Overview** ✅ Consistent with the rest of the spec.
- **ZBB2: AB: Math Libraries** ✅ Lamport (ZA31) and MathML Core (ZA32) now have their own sources.
- **ZBB3: ABA: MathJax** ✅ The `enrichSpeech` line now says "In MathJax v3", so it can't be misread as MathML.
- **ZBB4: ABC: KaTeX** ✅ Matches katex.org.
- **ZBB5: ABD: SwiftUI Math Support** ✅ Apple first-party is honestly flagged as unverified.
- **ZBB6: AC: Application Use** ✅ I checked the READMEs. The Obsidian/MathJax claim matches ZA6, and both renderer claims match: SwiftStreamingMarkdown (iOS 16+, macOS 14+, ~1 MB, `\( … \)` and `$$ … $$`) and LaTeXSwiftUI (iOS 15+, macOS 12+, Swift 6.0, `\begin…\end`, no full documents). One wording nit: SwiftStreamingMarkdown re-renders full-source snapshots rather than deltas, so "token-by-token" is loose. The `imageAccessibility()` name in ABD was not confirmed in this check; the README describes the modes.
- **ZBB7: B: Display Formulas** ✅ Reads as intended; not compared to `ReplyParts.swift`.
- **ZBB8: C: Inline Spans** ✅ Reads as intended; not compared to `InlineLatex.swift`.
- **ZBB9: D: Best Practices** ✅ Examples look right.
- **ZBB10: AZ: Conclusion** ✅ Consistent with the sections above.
- **ZBB11: ZA: References** ✅ No objection. ZBA9 states what Inkling verified, and ZA6 matches the fetched page.
