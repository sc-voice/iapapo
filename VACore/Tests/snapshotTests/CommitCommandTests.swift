import ArgumentParser
import Testing
import VACore
@testable import snapshot

/// Tests for `snapshot commit`. Output is checked through `line(for:message:)`,
/// which `run()` prints.
struct CommitCommandTests {
  @Test func parsesMessage() throws {
    let cmd = try CommitCommand.parse(["fix it"])
    #expect(cmd.message == "fix it")
  }

  @Test func lineUsesGitOnelineFormat() {
    #expect(CommitCommand.line(for: "abc123", message: "fix it") == "abc123 fix it")
  }
}
