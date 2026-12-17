import ArgumentParser
import Testing
import VACore
@testable import snapshot

/// Tests for `snapshot init`.
struct InitCommandTests {
  @Test func parsesHostPath() throws {
    let cmd = try InitCommand.parse(["/tmp/host-repo"])
    #expect(cmd.hostPath == "/tmp/host-repo")
  }
}
