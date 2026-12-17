import ArgumentParser
import Foundation
import Testing
@testable import VACore
@testable import snapshot

/// Tests for `snapshot log`. Output is checked through `line(for:)`, which
/// `run()` prints line by line.
struct LogCommandTests {
  @Test func parsesWithoutArguments() throws {
    _ = try LogCommand.parse([])
  }

  @Test func lineUsesGitOnelineFormat() {
    let commit = CommitInfo(
      id: "abc123",
      message: "fix it",
      author: "Ada <ada@example.com>",
      date: Date(timeIntervalSince1970: 1_700_000_000)
    )
    #expect(LogCommand.line(for: commit) == "abc123 fix it")
  }
}
