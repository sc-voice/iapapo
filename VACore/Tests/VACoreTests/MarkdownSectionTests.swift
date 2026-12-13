import Foundation
import Testing

@testable import VACore

private let sectionsZuid = ZUID.create(millis: 1_794_182_400_000, sequence: 3, signature: 0xBEEF)

/// Writes a Markdown file whose front matter names `sectionsZuid`.
private func writeSectionsDoc(body: String) throws -> String {
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("markdown-sections-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let path = directory.appendingPathComponent("07XN1j-Sections.md").path
  let text = "---\nzuid: \(sectionsZuid.description)\n---\n\n\(body)"
  try text.write(toFile: path, atomically: true, encoding: .utf8)
  return path
}

private actor EchoSummarizer: Summarizer {
  func summarize(_ text: String, sampling: SamplingMode) async throws -> String {
    "summary of \(text)"
  }
}

/// The zuid of the node whose `name` (headings) or `data["text"]` (text blocks, one line each)
/// matches `key`.
private func nodeZuid(_ key: String, in snapshot: GraphSnapshot) throws -> ZUID {
  let node = snapshot.nodes.first { node in
    node.data["text"] == .array([.string(key)])
  }
  return try #require(node).zuid
}

/// The zuid of the parent of the node whose key is `key`.
private func parentZuid(_ key: String, in snapshot: GraphSnapshot) throws -> ZUID {
  let child = try nodeZuid(key, in: snapshot)
  let edge = try #require(snapshot.edges.first { $0.toZUID == child && $0.type == "passage" })
  return edge.fromZUID
}

@Test func sectionsNestByHeadingLevel() async throws {
  let path = try writeSectionsDoc(body: """
  ## A
  A bla
  ### B
  B bla
  ### C
  C bla
  ## D
  D bla
  ### E
  E bla

  """)
  defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }

  let graph = try await MarkdownIngester(summarizer: EchoSummarizer()).ingest(path)
  let snapshot = await GraphSnapshot.fromGraph(graph)

  #expect(try parentZuid("## A", in: snapshot) == sectionsZuid)
  #expect(try parentZuid("A bla", in: snapshot) == nodeZuid("## A", in: snapshot))
  #expect(try parentZuid("### B", in: snapshot) == nodeZuid("## A", in: snapshot))
  #expect(try parentZuid("B bla", in: snapshot) == nodeZuid("### B", in: snapshot))
  #expect(try parentZuid("### C", in: snapshot) == nodeZuid("## A", in: snapshot))
  #expect(try parentZuid("C bla", in: snapshot) == nodeZuid("### C", in: snapshot))
  #expect(try parentZuid("## D", in: snapshot) == sectionsZuid)
  #expect(try parentZuid("D bla", in: snapshot) == nodeZuid("## D", in: snapshot))
  #expect(try parentZuid("### E", in: snapshot) == nodeZuid("## D", in: snapshot))
  #expect(try parentZuid("E bla", in: snapshot) == nodeZuid("### E", in: snapshot))
}

@Test func textBlockUsesPassageTextLabelAndSummary() async throws {
  let path = try writeSectionsDoc(body: "# Title\n\nOne block.\n")
  defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }

  let graph = try await MarkdownIngester(summarizer: EchoSummarizer()).ingest(path)
  let snapshot = await GraphSnapshot.fromGraph(graph)
  let block = try #require(snapshot.nodes.first { $0.data["text"] == .array([.string("One block.")]) })
  #expect(block.labels == ["Passage.text"])
  #expect(block.summary == "")
  #expect(block.lemmas == "")
  let heading = try #require(snapshot.nodes.first { $0.labels == ["Passage.heading"] })
  #expect(heading.labels == ["Passage.heading"])
  #expect(heading.data["text"] == .array([.string("# Title")]))
}

@Test func textPassageNameIsFirstFiveWordsThenEllipsis() async throws {
  let path = try writeSectionsDoc(body: "alpha beta gamma delta epsilon zeta\nmore\n")
  defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }

  let graph = try await MarkdownIngester(summarizer: EchoSummarizer()).ingest(path)
  let snapshot = await GraphSnapshot.fromGraph(graph)
  let block = try #require(snapshot.nodes.first { $0.labels == ["Passage.text"] })
  #expect(block.name == "¶ alpha beta gamma delta epsilon…")
}

@Test func headingNamesAreNumbered() async throws {
  let path = try writeSectionsDoc(body: "## A\nx\n### B\ny\n### C\nz\n## D\nw\n### E\nv\n")
  defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }

  let graph = try await MarkdownIngester(summarizer: EchoSummarizer()).ingest(path)
  let snapshot = await GraphSnapshot.fromGraph(graph)
  let names = snapshot.nodes.filter { $0.labels == ["Passage.heading"] }.map(\.name)
  #expect(Set(names) == ["1 A", "1.1 B", "1.2 C", "2 D", "2.1 E"])
}
