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
  let path = directory.appendingPathComponent("fixture.md").path
  let fences = frontMatter ?? "---\n"
    + "zuid: \(fixtureZuid().description)\n"
    + "slug: \"07XN1j-Fixture-Doc\"\n"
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

@Test func ingestsFixtureDoc() throws {
  let path = try writeFixture()
  defer { removeFixture(path) }

  let node = try MarkdownIngester().ingest(path)

  #expect(node.zuid == fixtureZuid())
  #expect(node.slug == "07XN1j-Fixture-Doc")
  #expect(node.labels == ["Markdown", "Artifact"])
  // Lemmas are stubbed: the lemmatizer is not built, so search cannot match.
  #expect(node.lemmas == "")
  #expect(node.data["contentRef"] == .string(path))
  #expect(node.data["stale"] == .bool(false))
  #expect(node.data["name"] == .string("Fixture Title"))
  #expect(node.data["summary"] == .string("A fixture document."))
  #expect(node.data["updated"] == .string("2026-12-02"))

  let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
  let expectedHash = SHA256.hash(data: bytes)
    .compactMap { String(format: "%02x", $0) }
    .joined()
  #expect(node.data["contentHash"] == .string(expectedHash))
}

@Test func contentHashChangesWithContent() throws {
  let path1 = try writeFixture()
  let path2 = try writeFixture(body: "# Fixture Title\n\nA different body.\n")
  defer { removeFixture(path1); removeFixture(path2) }

  let node1 = try MarkdownIngester().ingest(path1)
  let node2 = try MarkdownIngester().ingest(path2)

  #expect(node1.data["contentHash"] != node2.data["contentHash"])
}

@Test func fallsBackToSlugTitleWhenNoHeading() throws {
  let path = try writeFixture(body: "No heading here.\n")
  defer { removeFixture(path) }

  let node = try MarkdownIngester().ingest(path)

  #expect(node.data["name"] == .string("Fixture Doc"))
}

@Test func throwsOnMissingFrontMatter() throws {
  let path = try writeFixture(
    frontMatter: "# Not front matter\n",
    body: "body\n",
  )
  defer { removeFixture(path) }

  #expect(throws: MarkdownIngesterError.missingFrontMatter) {
    try MarkdownIngester().ingest(path)
  }
}

@Test func throwsOnMalformedFrontMatter() throws {
  let path = try writeFixture(frontMatter: "---\nslug not a pair\n---")
  defer { removeFixture(path) }

  #expect(
    throws: MarkdownIngesterError.malformedFrontMatter("slug not a pair"),
  ) {
    try MarkdownIngester().ingest(path)
  }
}

@Test func throwsOnMissingZUID() throws {
  let path = try writeFixture(
    frontMatter: "---\nslug: \"07XN1j-Fixture-Doc\"\n---",
  )
  defer { removeFixture(path) }

  #expect(throws: MarkdownIngesterError.missingField("zuid")) {
    try MarkdownIngester().ingest(path)
  }
}

@Test func throwsOnMissingSlug() throws {
  let path = try writeFixture(
    frontMatter: "---\nzuid: \(fixtureZuid().description)\n---",
  )
  defer { removeFixture(path) }

  #expect(throws: MarkdownIngesterError.missingField("slug")) {
    try MarkdownIngester().ingest(path)
  }
}

@Test func throwsOnInvalidZUID() throws {
  let path = try writeFixture(
    frontMatter: "---\nzuid: not-a-zuid\nslug: \"07XN1j-Fixture-Doc\"\n---",
  )
  defer { removeFixture(path) }

  #expect(throws: MarkdownIngesterError.invalidZUID("not-a-zuid")) {
    try MarkdownIngester().ingest(path)
  }
}

@Test func throwsOnMissingFile() {
  #expect(throws: MarkdownIngesterError.unreadableFile("/nonexistent/doc.md")) {
    try MarkdownIngester().ingest("/nonexistent/doc.md")
  }
}
