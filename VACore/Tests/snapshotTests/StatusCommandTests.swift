import ArgumentParser
import Testing
@testable import VACore
@testable import snapshot

/// Tests for `snapshot status`. Output is checked through `line(for:)`, which
/// `run()` prints line by line.
struct StatusCommandTests {
  @Test func parsesWithoutArguments() throws {
    _ = try StatusCommand.parse([])
  }

  @Test func lineUsesGitShortStatusFormat() {
    #expect(StatusCommand.line(for: Change(path: "a.txt", kind: .added)) == "A  a.txt")
    #expect(StatusCommand.line(for: Change(path: "b.txt", kind: .modified)) == "M  b.txt")
    #expect(StatusCommand.line(for: Change(path: "c.txt", kind: .removed)) == "D  c.txt")
  }
}
