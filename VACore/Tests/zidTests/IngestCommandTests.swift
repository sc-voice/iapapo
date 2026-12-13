import ArgumentParser
import Testing
import VACore
@testable import zid

/// A summarizer that fails if called, so a rejected path proves the file was
/// never read.
private struct NeverSummarizer: Summarizer {
  func summarize(_ text: String, sampling: SamplingMode) async throws -> String {
    Issue.record("summarizer should not be called")
    return ""
  }
}

struct IngestCommandTests {
  @Test func parsesPath() throws {
    let cmd = try IngestCommand.parse(["notes/doc.md"])
    #expect(cmd.path == "notes/doc.md")
  }

  @Test func rejectsNonMarkdownBeforeReading() async {
    await #expect(throws: ValidationError.self) {
      _ = try await IngestCommand.graphJSON(
        path: "/nonexistent/notes.txt",
        summarizer: NeverSummarizer(),
      )
    }
  }

  @Test func rejectsFileWithNoExtension() async {
    await #expect(throws: ValidationError.self) {
      _ = try await IngestCommand.graphJSON(
        path: "/nonexistent/notes",
        summarizer: NeverSummarizer(),
      )
    }
  }
}
