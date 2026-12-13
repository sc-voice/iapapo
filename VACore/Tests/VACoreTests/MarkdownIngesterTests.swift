import CryptoKit
import Foundation
import Testing

@testable import VACore

// Fixtures: a deterministic ZUID and a small temp doc. The real docs in
// doc/ are the self-validation acceptance test, not a unit fixture.

/// 2026-11-09T00:00:00Z, so the ZUID is deterministic.
private let fixtureMillis: UInt64 = 1_794_182_400_000

private func fixtureZuid() -> ZUID {
  ZUID.create(millis: fixtureMillis, sequence: 7, signature: 0xDEAD_BEEF)
}

/// Writes a fixture Markdown doc and returns its path.
private func writeFixture(
  frontMatter: String? = nil,
  body: String = "# Fixture Title\n\nFixture body.\n",
) throws -> String {
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("markdown-ingester-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(
    at: directory,
    withIntermediateDirectories: true,
  )
  let path = directory.appendingPathComponent("07XN1j-Fixture-Doc.md").path
  let fences = frontMatter ?? "---\n"
    + "zuid: \(fixtureZuid().description)\n"
    + "description: \"A fixture document.\"\n"
    + "updated: 2026-12-02\n"
    + "---"
  try (fences + "\n\n" + body).write(
    toFile: path,
    atomically: true,
    encoding: .utf8,
  )
  return path
}

/// Removes the temp directory containing `path`.
private func removeFixture(_ path: String) {
  let directory = (path as NSString).deletingLastPathComponent
  try? FileManager.default.removeItem(atPath: directory)
}

/// A stub summarizer: records the text it was asked to summarize and returns
/// a fixed summary, so ingestion tests stay deterministic and offline.
private actor StubSummarizer: Summarizer {
  let summary: String
  private(set) var input: String?

  init(summary: String = "stub summary") {
    self.summary = summary
  }

  func summarize(_ text: String, sampling: SamplingMode) async throws -> String {
    input = text
    return summary
  }
}

@Test func ingestsFixtureDoc() async throws {
  let path = try writeFixture()
  defer { removeFixture(path) }

  var lemmatizer = Lemmatizer(lang: "en")
  let expectedLemmas = lemmatizer.lemmatizeForSqlData("stub summary")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path,
    summarizer: StubSummarizer(),
    lemmatizer: &lemmatizer,
  )

  #expect(node.zuid == fixtureZuid())
  #expect(node.labels == ["Markdown", "Artifact"])
  #expect(node.summary == "stub summary")
  // Lemmas come from the summary, not the body.
  #expect(node.lemmas == expectedLemmas)
  #expect(!node.lemmas.contains("fixture"))
  #expect(node.data["contentRef"] == .string(path))
  #expect(node.data["stale"] == .bool(false))
  #expect(node.data["name"] == .string("Fixture Title"))
  // The summary comes from the summarizer, not the front matter.
  #expect(node.data["summary"] == .string("stub summary"))
  #expect(node.data["updated"] == .string("2026-12-02"))

  let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
  let expectedHash = SHA256.hash(data: bytes)
    .compactMap { String(format: "%02x", $0) }
    .joined()
  #expect(node.data["contentHash"] == .string(expectedHash))
}

@Test func summaryExcludesYAMLFrontMatter() async throws {
  let path = try writeFixture()
  defer { removeFixture(path) }
  let stub = StubSummarizer()

  var lemmatizer = Lemmatizer(lang: "en")
  _ = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path,
    summarizer: stub,
    lemmatizer: &lemmatizer,
  )

  let input = await stub.input
  #expect(input?.contains("# Fixture Title") == true)
  #expect(input?.contains("Fixture body.") == true)
  // The YAML front matter is never sent to the summarizer.
  #expect(input?.contains("---") == false)
  #expect(input?.contains("zuid:") == false)
  #expect(input?.contains("description:") == false)
  #expect(input?.contains("updated:") == false)
}

@Test func contentHashChangesWithContent() async throws {
  let path1 = try writeFixture()
  let path2 = try writeFixture(body: "# Fixture Title\n\nA different body.\n")
  defer { removeFixture(path1); removeFixture(path2) }

  let stub = StubSummarizer()
  var lemmatizer = Lemmatizer(lang: "en")
  let node1 = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path1,
    summarizer: stub,
    lemmatizer: &lemmatizer,
  )
  let node2 = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path2,
    summarizer: stub,
    lemmatizer: &lemmatizer,
  )

  #expect(node1.data["contentHash"] != node2.data["contentHash"])
}

@Test func fallsBackToFileStemTitleWhenNoHeading() async throws {
  let path = try writeFixture(body: "No heading here.\n")
  defer { removeFixture(path) }

  var lemmatizer = Lemmatizer(lang: "en")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path,
    summarizer: StubSummarizer(),
    lemmatizer: &lemmatizer,
  )

  #expect(node.data["name"] == .string("Fixture Doc"))
}

@Test func throwsOnMissingFrontMatter() async throws {
  let path = try writeFixture(
    frontMatter: "# Not front matter\n",
    body: "body\n",
  )
  defer { removeFixture(path) }

  await #expect(throws: MarkdownIngesterError.missingFrontMatter) {
    var lemmatizer = Lemmatizer(lang: "en")
    try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
      path,
      summarizer: StubSummarizer(),
      lemmatizer: &lemmatizer,
    )
  }
}

@Test func throwsOnMalformedFrontMatter() async throws {
  let path = try writeFixture(frontMatter: "---\nnot a pair\n---")
  defer { removeFixture(path) }

  await #expect(
    throws: MarkdownIngesterError.malformedFrontMatter("not a pair"),
  ) {
    var lemmatizer = Lemmatizer(lang: "en")
    try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
      path,
      summarizer: StubSummarizer(),
      lemmatizer: &lemmatizer,
    )
  }
}

@Test func throwsOnMissingZUID() async throws {
  let path = try writeFixture(
    frontMatter: "---\ndescription: \"A fixture document.\"\n---",
  )
  defer { removeFixture(path) }

  await #expect(throws: MarkdownIngesterError.missingField("zuid")) {
    var lemmatizer = Lemmatizer(lang: "en")
    try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
      path,
      summarizer: StubSummarizer(),
      lemmatizer: &lemmatizer,
    )
  }
}

@Test func throwsOnInvalidZUID() async throws {
  let path = try writeFixture(
    frontMatter: "---\nzuid: not-a-zuid\n---",
  )
  defer { removeFixture(path) }

  await #expect(throws: MarkdownIngesterError.invalidZUID("not-a-zuid")) {
    var lemmatizer = Lemmatizer(lang: "en")
    try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
      path,
      summarizer: StubSummarizer(),
      lemmatizer: &lemmatizer,
    )
  }
}

@Test func throwsOnMissingFile() async throws {
  await #expect(
    throws: MarkdownIngesterError.unreadableFile("/nonexistent/doc.md"),
  ) {
    var lemmatizer = Lemmatizer(lang: "en")
    try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
      "/nonexistent/doc.md",
      summarizer: StubSummarizer(),
      lemmatizer: &lemmatizer,
    )
  }
}

/// Integration test: needs the on-device Apple model. Checks shape, not
/// wording, since the model's output varies between runs. The summary is
/// derived from the Markdown body alone — never the YAML front matter.
/// The test input is the ZUID spec in doc/, not a copy of it.
/// Tag for tests that use the real on-device model. Run with `make test-integration`.
extension Tag {
  @Tag static var integration: Self
}

@Test(
  .tags(.integration),
  .enabled(
    if: ProcessInfo.processInfo.environment["VA_INTEGRATION"] != nil,
    "set VA_INTEGRATION=1 to run tests that use the on-device model",
  ),
)
func ingestsDocWithActualSummary() async throws {
  // #filePath is VACore/Tests/VACoreTests/MarkdownIngesterTests.swift; the
  // repo root is four levels up.
  let repo = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let url = repo.appendingPathComponent(
    "doc/07XNJx-ZUID-A-FuzzyID-for-Humans.md",
  )

  var lemmatizer = Lemmatizer(lang: "en")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    url.path,
    summarizer: LLMProvider.appleFoundationModels,
    lemmatizer: &lemmatizer,
  )

  // Deterministic fields: exact values from the doc's front matter and body.
  let expectedZUID = try ZUID.fromString("07XNJxkTgVQCO_mij8uSf1")
  #expect(node.zuid == expectedZUID)
  #expect(node.labels == ["Markdown", "Artifact"])
  #expect(node.data["name"] == .string("ZUID: A FuzzyID for Humans"))
  #expect(node.data["stale"] == .bool(false))
  #expect(node.data["contentRef"] == .string(url.path))

  let bytes = try Data(contentsOf: url)
  let expectedHash = SHA256.hash(data: bytes)
    .compactMap { String(format: "%02x", $0) }
    .joined()
  #expect(node.data["contentHash"] == .string(expectedHash))

  // Summary: content checks that do not depend on wording.
  guard case .string(let summary) = node.data["summary"] else {
    Issue.record("ingest produced no summary")
    return
  }

  #expect(!summary.isEmpty)
  #expect(summary.lowercased().contains("zuid"))
  let sentences = summary.filter { ".!?".contains($0) }.count
  #expect((2 ... 4).contains(sentences))

  // The reference text for parity testing was generated by scripts/summarize.sh
  // Scores are stable but prone to envornmental drift, so parity is pragmatically low
  let reference = zuidReferenceSummary
  let overlap = jaccard(wordSet(summary), wordSet(reference))
  print("DEBUG-OVERLAP-SCORE: \(overlap)")
  if overlap < 0.4 { // low expectations but accounts for variation of expression
    print("DEBUG-INGESTED: \(summary)")
    print("DEBUG-REFERENCE: \(reference)")
  }
  #expect(overlap >= 0.5)
  // The summary is derived from the body, not the YAML front matter.
  #expect(!summary.contains("---"))
  #expect(!summary.contains("zuid:"))
  #expect(!summary.contains("slug:"))
  #expect(!summary.contains("description:"))
  #expect(!summary.contains("agent_instructions:"))

  // Lemmas are space-padded and non-empty; their words depend on wording,
  // so the exact-lemma check is in lemmasOfZuidDocSummary.
  #expect(node.lemmas.hasPrefix(" ") && node.lemmas.hasSuffix(" "))
  #expect(node.lemmas != " ")
}

/// One mock body→summary pair. The pair applies when the body contains
/// `needle`.
private struct MockPair: Sendable {
  let needle: String
  let summary: String
}

/// A mock summarizer for lemma tests: returns the summary of the first pair
/// whose needle the body contains. It throws on an unknown body, so a test
/// cannot pass on the wrong input.
private struct MockSummarizer: Summarizer {
  let pairs: [MockPair]

  func summarize(_ text: String, sampling: SamplingMode) async throws -> String {
    guard let pair = pairs.first(where: { text.contains($0.needle) }) else {
      throw MockSummarizerError.unknownBody
    }
    return pair.summary
  }
}

private enum MockSummarizerError: Error {
  case unknownBody
}

@Test func lemmasMatchMockSummary() async throws {
  // "Atlas" appears only in the body, so it must not reach the lemmas.
  let path = try writeFixture(
    body: "# Atlas Notes\n\nAtlas met the team to discuss their work.\n",
  )
  defer { removeFixture(path) }
  let summarizer = MockSummarizer(pairs: [
    MockPair(
      needle: "Atlas Notes",
      summary: "Suffering cats went home. Dogs kept running.",
    )
  ])

  var lemmatizer = Lemmatizer(lang: "en")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path,
    summarizer: summarizer,
    lemmatizer: &lemmatizer,
  )

  #expect(node.data["summary"] == .string(
    "Suffering cats went home. Dogs kept running."))
  #expect(node.lemmas == " suffer cat go home dog keep run ")
  #expect(!node.lemmas.contains("atlas"))
}

@Test func emptySummaryYieldsBlankLemmas() async throws {
  let path = try writeFixture(body: "# Empty Note\n\nNothing to summarize.\n")
  defer { removeFixture(path) }
  let summarizer = MockSummarizer(pairs: [
    MockPair(needle: "Empty Note", summary: "")
  ])

  var lemmatizer = Lemmatizer(lang: "en")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    path,
    summarizer: summarizer,
    lemmatizer: &lemmatizer,
  )

  #expect(node.lemmas == " ")
}


/// Reference summary of the ZUID doc. The integration test compares a live
/// summary against it; `lemmasOfZuidDocSummary` uses it as a canned summary.
private let zuidReferenceSummary = "ZUID is a 22-character identifier designed for humans and agents, offering brevity, uniqueness, and clear time sorting using a modified UUID format. It uses a base-63 encoding with two parts—a timestamp and a signature—allowing mnemonic nicknames that are easy to remember and type. The system supports meaningful grouping, audio recognition, and double-click usability while maintaining sortability and identity."

@Test func lemmasOfZuidDocSummary() async throws {
  let repo = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let url = repo.appendingPathComponent(
    "doc/07XNJx-ZUID-A-FuzzyID-for-Humans.md",
  )
  // The body contains "ZUID", so the mock returns the reference summary.
  let summarizer = MockSummarizer(pairs: [
    MockPair(needle: "ZUID", summary: zuidReferenceSummary)
  ])

  var lemmatizer = Lemmatizer(lang: "en")
  let node = try await MarkdownIngester(summarizer: StubSummarizer()).ingestLegacy(
    url.path,
    summarizer: summarizer,
    lemmatizer: &lemmatizer,
  )

  #expect(node.data["summary"] == .string(zuidReferenceSummary))
  #expect(node.lemmas.contains(" zuid "))
  #expect(node.lemmas.contains(" identifier "))
  // The slug is front matter, not summary, so its token must be absent.
  // (The doc's front matter still carries `slug`; the ingester ignores it.)
  #expect(!node.lemmas.contains("07xnjx"))
}

@Test func ingestReturnsGraphWithOneArtifactNode() async throws {
  let path = try writeFixture()
  defer { removeFixture(path) }

  let graph = try await MarkdownIngester(summarizer: StubSummarizer()).ingest(path)
  let json = await GraphSnapshot.fromGraph(graph)
  #expect(json.nodes.count == 4)
  #expect(json.edges.count == 3)
  let artifact = try #require(json.nodes.first { $0.zuid == fixtureZuid() })
  #expect(artifact.labels == ["Markdown", "Artifact"])
  #expect(artifact.name == "Fixture Title")
  #expect(artifact.summary == "stub summary")
  #expect(artifact.lemmas == "")
  #expect(artifact.data["name"] == nil)
  #expect(artifact.data["summary"] == nil)
  #expect(artifact.data["stale"] == nil)
  #expect(artifact.data["updated"] == nil)
}

@Test func ingestAddsPassageYAMLNodeLinkedByPassageEdge() async throws {
  let path = try writeFixture()
  defer { removeFixture(path) }

  let graph = try await MarkdownIngester(summarizer: StubSummarizer()).ingest(path)
  let json = await GraphSnapshot.fromGraph(graph)
  let yaml = try #require(json.nodes.first { $0.labels == ["Passage.yaml"] })
  #expect(yaml.name == "Fixture Title YAML")
  let edge = try #require(json.edges.first { $0.toZUID == yaml.zuid })
  #expect(edge.type == "passage")
  #expect(edge.fromZUID == fixtureZuid())
  #expect(edge.toZUID == yaml.zuid)
  #expect(yaml.data["text"] == .array([.string("zuid: \(fixtureZuid().description)"), .string("description: \"A fixture document.\""), .string("updated: 2026-12-02")]))
}

@Test func ingestWithLemmatizerFillsLemmas() async throws {
  let path = try writeFixture()
  defer { removeFixture(path) }

  let lemmatizer = Lemmatizer(lang: "en")
  let expected = lemmatizer.lemmatizeForSqlData("stub summary")
  let graph = try await MarkdownIngester(
    summarizer: StubSummarizer(),
    lemmatizer: lemmatizer,
  ).ingest(path)
  let json = await GraphSnapshot.fromGraph(graph)
  #expect(json.nodes[0].lemmas == expected)
}
