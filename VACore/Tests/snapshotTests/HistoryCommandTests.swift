import ArgumentParser
import Foundation
import Testing
@testable import VACore
@testable import snapshot

/// Tests for `snapshot history`. Output is checked through `line(for:)`, which
/// `run()` prints line by line.
struct HistoryCommandTests {
  @Test func parsesPath() throws {
    let cmd = try HistoryCommand.parse(["a.txt"])
    #expect(cmd.path == "a.txt")
  }

  @Test func lineUsesGitOnelineFormat() {
    let commit = CommitInfo(
      id: "abc123",
      message: "fix it",
      author: "Ada <ada@example.com>",
      date: Date(timeIntervalSince1970: 1_700_000_000)
    )
    #expect(HistoryCommand.line(for: commit) == "abc123 fix it")
  }
}
