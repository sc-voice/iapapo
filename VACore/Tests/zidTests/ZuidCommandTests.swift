import ArgumentParser
import Testing
import VACore
@testable import zid

/// Tests for `zid zuid`. Output is checked through `timeReport(for:)`, which
/// `run()` prints line by line.
struct ZuidCommandTests {
  /// 2026-11-09T00:00:00Z, the same fixed time as ZUIDTests.
  private let testMillis: UInt64 = 1_794_182_400_000

  @Test func parsesTimeFlagAndPrefix() throws {
    let cmd = try ZuidCommand.parse(["--time", "07XQab"])
    #expect(cmd.time)
    #expect(cmd.words == ["07XQab"])
  }

  @Test func parsesNoArgumentsAsNewZuid() throws {
    let cmd = try ZuidCommand.parse([])
    #expect(!cmd.time)
    #expect(cmd.words.isEmpty)
  }

  @Test func timeReportGivesStartOfFullZuid() throws {
    let id = ZUID.create(millis: testMillis, sequence: 0, signature: 0)
    let report = try ZuidCommand.timeReport(for: id.text)
    #expect(report[0] == "2026-11-09T00:00:00.000Z")
    #expect(report[1].hasPrefix("resolution: "))
  }

  @Test func timeReportAcceptsTimeBlockAlone() throws {
    let id = ZUID.create(millis: testMillis, sequence: 0, signature: 0)
    let fromBlock = try ZuidCommand.timeReport(for: id.timeId)
    let fromText = try ZuidCommand.timeReport(for: id.text)
    #expect(fromBlock == fromText)
  }

  @Test func timeReportRejectsEmptyPrefix() {
    #expect(throws: ValidationError.self) {
      try ZuidCommand.timeReport(for: "")
    }
  }
}
