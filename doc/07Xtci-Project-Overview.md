---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "Karl Lew"
collection: iaapapo
name: Project Overview
summary: "Orientation map of the IaPapo project so agents can find the right files and docs without reading the source"
slug: "07Xtci-Project-Overview"
status: "draft"
type: "iapapo.md"
zuid: 07XtcisZUugCqyABONR3uH
---

# Project Overview

## A: Overview
IaPapo is an on-device voice assistant (VA) app for Mac (developed for iOS) and iPadOS (primary mobile device), with a shared Swift package and macOS command-line tools. The wake word is "IaPapo" (ee-yah-PAH-poh).

The target user is a low-vision knowledge worker who conceives of knowledge as a graph that digests new information dynamically with while archiving information with less immediate relevance. The VA helps the target user manage their personal knowledge graph as they work across different devices: Mac (developed for iOS) for heavy duty work, iPad for medium work and iPhone for highly mobile needs.
### AA: How to Use This Document
- AA1: Use it to pick the few files a task needs, then read only those.
- AA2: The source is authoritative. File and type descriptions here are a summary of doc comments as of 2026-12-25.
- AA3: Design docs marked draft may describe things that are not built.
- AA4: Do not read `local/`. Skip `lab/`, `models/` and `media/` unless the task is about the wake word.
- AA5: When you add, move or remove a source file or doc, update its row here.

## B: Layout

| Path | Content |
| :--- | :------ |
| `VA/` | Xcode project: SwiftUI app (`VA/VA/`), tests, `scripts/bump-version.sh` |
| `VACore/` | Swift package: `VACore`, `VACoreSpeech`, CLIs, tests |
| `doc/` | design docs, `<zid prefix>-Title.md` |
| `scripts/` | wake-word training and evaluation (shell, `scripts/python/`), voice helpers |
| `graph/` | graph schema and samples (recipe, tree, outline) |
| `models/` | archived wake-word runs |
| `media/` | cues, wake-word audio, attribution |
| `grafty/`, `pi/`, `test/` | schema, pi extensions, fixtures |

The app imports `VACore` only. It has its own `VA/VA/SpeechModel.swift`; `VACoreSpeech` serves the `transcribe` CLI.

## C: VACore
All files are in `VACore/Sources/VACore/`.

| Area | Files | Role |
| :--- | :---- | :--- |
| Agent | `VAAgent`, `VAActor`, `VAEvent`, `VATransition`, `VAState`, `VAEntry`, `VASession`, `VAConfig` | events in, events out; actors perform outputs |
| Chat | `ChatTurn`, `ReplyParts`, `InlineLatex`, `PromptClass` | turn status, reply text and math |
| LLM | `LLMClient`, `LLMProvider`, `LLMModel`, `LLMModelDiscovery`, `OpenAICompletionsClient`, `SSEStreamParser`, `AppleFoundationModelsClient`, `AppleSummarizer`, `JSONValue` | Apple models and OpenAI-compatible servers |
| Wake word | `Resampler`, `ArrayResampler`, `HopCutter`, `SlidingWindow`, `LogMel`, `WakeScorer`, `WakeMonitor`, `WakeEventRule`, `WAVStreamer` (test helper) | 48 kHz audio to wake scores and events |
| Graph | `Graph`, `InMemoryGraph`, `NodeFilter`, `PredicateGraph`, `Outline`, `MarkdownIngester`, `RootedTree`, `Lemmatizer` | graph model, queries, Markdown and RootedTree ingestion |
| IDs | `ZUID`, `OPB64`, `OPB63_64` | UUIDv7 with a base-63 text form |
| Snapshot | `Snapshot`, `SnapshotGit`, `SnapshotGitMac`, `SnapshotSwiftyGit` | git-format history of one folder, merge-back to a Git repo |
| Other | `AppSettings`, `VALogger`, `DirectoryGraph` | settings protocol, tagged logging, live directory-to-graph projection |

- C1: Conversation states are `inactive`, `idle`, `listening`, `thinking`, `speaking`.
- C2: `InMemoryGraph` is the only graph store implemented; SQLite and Relate are planned.
- C3: `wakenet.mlmodelc` is a gitignored resource. Build it with `make build-model RUN=<run id>` on a fresh checkout.

## D: App
All files are in `VA/VA/`.

| Area | Files |
| :--- | :---- |
| Entry and tabs | `VAApp`, `ContentView`, `SettingsView`, `ModelView`, `BackgroundWrapper` |
| Voice | `VoiceAgent`, `Microphone`, `SpeechModel`, `Speaker`, `CuePlayer`, `PlaybackQueue`, `AudioSessionModel`, `SpeechDownloadView` |
| Chat display | `ChatTurnView`, `MathBlockView`, `TextMetrics`, `VAStyle` |
| LLM setup | `LLMProviderSheet`, `LLMProviderStore` (keys in Keychain) |
| Wake word | `WakeScoreModel`, `WakeHistoryView`, `LevelRing`, `TrainingWizard`, `AudioSampleView`, `WakeWordSamples` |
| Graph UI | `OutlineSidebar` + `OutlineModel` (static `app-ux-tree.json` chrome over a live `DirectoryGraph` of the Snapshots folder), `A2Surface` |
| Other | `AppSettingsStore`, `EventLog`, `Attribution`, `Version` (set by the build; do not edit) |

## E: Tools and Build

### EA: Command-Line Tools
- EA1: `zid zuid` prints a ZUID; `zid ingest PATH` ingests a Markdown file into a graph as JSON.
- EA2: `snapshot init|commit|status|log|history|sync`.
- EA3: `transcribe <audio file>` runs on-device transcription.
- EA4: `eval_take` scores a recorded take with a run's model.

### EB: Commands
Run from the project root. `make help` lists all targets.

| Command | Purpose |
| :------ | :------ |
| `make install` | check Xcode and macOS versions, set up Python (`uv`), resolve packages |
| `make build-core`, `make build-app` | build the package and CLIs, or the app for the simulator |
| `make test-core`, `make test-cli`, `make test-app` | tests |
| `make test-integration` | tests that use the on-device model (slow) |
| `make test-wakeword` | wake-word parity, Python against Swift |
| `make format` | apply `.swiftformat` (2-space indent, 80 columns) |

## F: Design Docs
Paths are `doc/<name>.md`.

| Topic | Name | Covers |
| :---- | :--- | :----- |
| Product | `07WVS9-IaPapo-Voice-Assistant` | dialog model |
| Wake word | `07WqEV-Wakeword-Research` | how the design was reached |
| Wake word | `07Wqf0-Wakeword-Training` | training pipeline |
| Voices | `07WyaA-speechVoices-MacOS-developeted-for-iPad` | OS voice behavior |
| LLM | `07XCPi-LLMProvider-and-LLMModel` | providers and models |
| LLM | `07XD8x-LLM-openai-completions` | chat and discovery protocol |
| LLM | `07Xj8x-Pi-Coding-Agent-LLM-Interactions` | pi reference |
| Chat | `07XjIf-VA-Multi-Turn-Chat-Session` | multi-turn design |
| Chat | `07XN1j-ChatTurns-and-Provenance` | ChatTurn as a graph node |
| Chat | `07XmgT-Markdown-with-Math` | math rendering spec |
| Graph | `07XHfd-Application-Graph-Model` | the model contract |
| Graph | `07Xb7O-findNodes-and-PredicateGraph` | query entry point |
| Graph | `07XKsd-Graph-Search-with-Lemmas` | search rules |
| Graph | `07XQab-Graph-Artifact-Ingestion` | Markdown to graph |
| Graph | `07XQ0b-Neo4j-Relate-GraphStore` | store trial |
| Graph | `07XwAT-Graph-API` | the graph model public API (reference) |
| Graph | `07XwJj-RootedTree-API` | the RootedTree format public API (reference) |
| UI | `07XLkJ-WorkGraph-as-the-new-Chat` | WorkGraph proposal |
| UI | `07XLcv-A2UI-Google-Agentic-UI`, `07XLe2-A2UI-for-Graph-Models` | A2UI analysis |
| UI | `07XZzo-NavigationSplitView-with-Outline` | three-column layout |
| Snapshot | `07XegA-Snapshot-for-Git` | design (implemented) |
| Snapshot | `07XtEC-Snapshot-API` | public API and CLI (reference) |
| Snapshot | `07XtSM-Snapshot-iCloud` | iCloud sync design |
| Snapshot | `07XqGw-File-Sharing-Investigation` | transport options |
| IDs | `07XNJx-ZUID-A-FuzzyID-for-Humans` | ZUID |
| Templates | `07XkU6-Markdown-Template`, `07Xta7-Markdown-Design-Template`, `07Xw8f-API-Reference-Template` | document layouts |
| Voice pipeline | `07Xypl-Voice-Service-API` | VoiceService public API |

## Z: End Matter

### ZA: References
- ZA1: doc/07XkU6-Markdown-Template.md — markdown template
- ZA2: Makefile — build and test targets
- ZA3: VACore/Package.swift — package targets
