import ArgumentParser
import Foundation
import Testing
import VACore
@testable import snapshot

/// Tests for `snapshot sync`. Output is checked through `line(for:)`, which
/// `run()` prints.
struct SyncCommandTests {
  @Test func parsesWithoutArguments() throws {
    _ = try SyncCommand.parse([])
  }

  @Test func parsesExpectedCommitId() throws {
    let cmd = try SyncCommand.parse(["abc123"])
    #expect(cmd.commitId == "abc123")
  }

  @Test func commitIdDefaultsToNil() throws {
    let cmd = try SyncCommand.parse([])
    #expect(cmd.commitId == nil)
  }

  @Test func lineUsesMergedOutcome() {
    let report = MergeBackReport(
      outcome: .merged, mergedFiles: ["a.txt"], refusedFiles: [], mergeFailPath: nil)
    #expect(SyncCommand.line(for: report) == "Synced")
  }

  @Test func lineUsesRefusedFilesAndMergeFailPath() {
    let report = MergeBackReport(
      outcome: .refused,
      mergedFiles: [],
      refusedFiles: ["a.txt", "b.txt"],
      mergeFailPath: URL(fileURLWithPath: "/sr/.snapshot/merge_fail.md"))
    #expect(SyncCommand.line(for: report)
      == "Refused: a.txt, b.txt (see /sr/.snapshot/merge_fail.md)")
  }

  @Test func lineUsesRefusedFilesWithoutMergeFailPath() {
    let report = MergeBackReport(
      outcome: .refused, mergedFiles: [], refusedFiles: ["a.txt"], mergeFailPath: nil)
    #expect(SyncCommand.line(for: report) == "Refused: a.txt")
  }
}
