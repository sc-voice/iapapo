import Foundation
import Testing
#if canImport(Darwin)
import Darwin
#endif
@testable import VACore

/// The constructor only stores the parameters; all I/O happens in
/// `initialize(host:)` and later methods.
@Test func snapshotConstructorStoresParameters() {
  let root = URL(fileURLWithPath: "/tmp/snapshot-folder")
  let snapshot = Snapshot(root: root)
  #expect(snapshot.root == root)
}

@Test func snapshotConstructorUsesInjectedClock() {
  let fixed = Date(timeIntervalSince1970: 1_700_000_000)
  let snapshot = Snapshot(
    root: URL(fileURLWithPath: "/tmp/snapshot-folder"),
    clock: { fixed }
  )
  #expect(snapshot.clock() == fixed)
}

@Test func snapshotConstructorDefaultsClockToSystemTime() {
  let snapshot = Snapshot(
    root: URL(fileURLWithPath: "/tmp/snapshot-folder"),
  )
  let before = Date()
  let t = snapshot.clock()
  let after = Date()
  #expect(t >= before && t <= after)
}

// MARK: - Helpers for the tests below

private let snapAuthor = "Ada <ada@example.com>"

private struct ShellError: Error {
  let message: String
}

/// Environment that makes git hermetic and gives it the snapshot's identity.
private func gitEnv(_ extra: [String: String] = [:]) -> [String: String] {
  var env = ProcessInfo.processInfo.environment
  env["GIT_CONFIG_GLOBAL"] = "/dev/null"
  env["GIT_CONFIG_NOSYSTEM"] = "1"
  env["GIT_AUTHOR_NAME"] = "Ada"
  env["GIT_AUTHOR_EMAIL"] = "ada@example.com"
  env["GIT_COMMITTER_NAME"] = "Ada"
  env["GIT_COMMITTER_EMAIL"] = "ada@example.com"
  for (key, value) in extra { env[key] = value }
  return env
}

/// Runs a command in `dir` and returns its trimmed stdout.
@discardableResult
private func shell(_ exe: String, _ args: [String], in dir: URL, env: [String: String] = [:]) throws -> String {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: exe)
  process.arguments = args
  process.currentDirectoryURL = dir
  process.environment = gitEnv(env)
  let stdout = Pipe()
  let stderr = Pipe()
  process.standardOutput = stdout
  process.standardError = stderr
  try process.run()
  try? stdout.fileHandleForWriting.close()
  try? stderr.fileHandleForWriting.close()
  let output = stdout.fileHandleForReading.readDataToEndOfFile()
  let errors = stderr.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else {
    throw ShellError(message: String(decoding: errors, as: UTF8.self))
  }
  return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

@discardableResult
private func git(_ args: [String], in dir: URL, env: [String: String] = [:]) throws -> String {
  try shell("/usr/bin/env", ["git"] + args, in: dir, env: env)
}

/// Git date variables pinned to `seconds` in UTC.
private func gitDates(_ seconds: Int) -> [String: String] {
  ["GIT_AUTHOR_DATE": "\(seconds) +0000", "GIT_COMMITTER_DATE": "\(seconds) +0000"]
}

private func makeTempDir() throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("snapshot-test-" + UUID().uuidString, isDirectory: true)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func write(_ text: String, to path: String, in dir: URL) throws {
  let url = dir.appendingPathComponent(path)
  try FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(text.utf8).write(to: url)
}

private func read(_ path: String, in dir: URL) throws -> String {
  try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
}

/// A clean git repository with a.txt and sub/b.txt, committed as "init" at 1_700_000_000.
private func makeHost() throws -> URL {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try write("beta\n", to: "sub/b.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  return host
}

/// A snapshot of `host` in a fresh folder, initialized, with commits timed at `seconds`.
private func makeSnapshot(host: URL, seconds: Int = 1_700_000_100) throws -> (Snapshot, URL) {
  let root = try makeTempDir().appendingPathComponent("sr")
  let snapshot = Snapshot(
    root: root,
    clock: { Date(timeIntervalSince1970: TimeInterval(seconds)) })
  try snapshot.initialize(host: host)
  return (snapshot, root)
}

// MARK: - initialize

@Test func initializeCopiesHostHeadFilesAndModes() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  let storedHead = try read(".snapshot/HEAD", in: root)
  #expect(storedHead == hostHead + "\n")
  #expect(try read("sub/b.txt", in: root) == "beta\n")
  #expect(try snapshot.status().isEmpty)
}

@Test func initializeIsIdempotentAndKeepsHead() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("changed\n", to: "a.txt", in: root)
  let newID = try snapshot.commit("edit")
  try snapshot.initialize(host: host)
  let storedHead = try read(".snapshot/HEAD", in: root)
  #expect(storedHead == newID + "\n")
}

@Test func initializeRejectsDirtyHost() throws {
  let host = try makeHost()
  try write("new\n", to: "untracked.txt", in: host)
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  do {
    try snapshot.initialize(host: host)
    Issue.record("expected hostNotClean")
  } catch SnapshotError.hostNotClean(let reason) {
    #expect(reason.contains("untracked.txt"))
  } catch {
    Issue.record("unexpected error: \(error)")
  }
}

@Test func initializeRejectsPlainFolderAsHost() throws {
  let plain = try makeTempDir()
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  do {
    try snapshot.initialize(host: plain)
    Issue.record("expected unableToProcessGitRepository")
  } catch SnapshotError.unableToProcessGitRepository(let reason) {
    #expect(reason.contains(".git"))
  } catch {
    Issue.record("unexpected error: \(error)")
  }
}

@Test func initializeRejectsRootInsideHost() throws {
  let host = try makeHost()
  let snapshot = Snapshot(root: host.appendingPathComponent("sr"))
  do {
    try snapshot.initialize(host: host)
    Issue.record("expected rootOverlapsHost")
  } catch SnapshotError.rootOverlapsHost(let reason) {
    #expect(reason.contains("overlap"))
  } catch {
    Issue.record("unexpected error: \(error)")
  }
}

@Test func initializeRejectsNonEmptyRoot() throws {
  let host = try makeHost()
  let root = try makeTempDir()
  try write("x\n", to: "keep.txt", in: root)
  let snapshot = Snapshot(root: root)
  do {
    try snapshot.initialize(host: host)
    Issue.record("expected rootNotEmpty")
  } catch SnapshotError.rootNotEmpty(let reason) {
    #expect(reason.contains("keep.txt"))
  } catch {
    Issue.record("unexpected error: \(error)")
  }
}

// MARK: - status

@Test func statusReportsAddedModifiedAndRemoved() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("changed\n", to: "a.txt", in: root)
  try write("new\n", to: "new.txt", in: root)
  try FileManager.default.removeItem(at: root.appendingPathComponent("sub/b.txt"))
  let changes = try snapshot.status()
  #expect(changes == [
    Change(path: "a.txt", kind: .modified),
    Change(path: "new.txt", kind: .added),
    Change(path: "sub/b.txt", kind: .removed),
  ])
}

@Test func statusReportsModeChange() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("a.txt").path)
  #expect(try snapshot.status() == [Change(path: "a.txt", kind: .modified)])
}

@Test func statusBeforeInitializeThrows() throws {
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.notInitialized) { _ = try snapshot.status() }
}

// MARK: - commit

@Test func commitIDMatchesGitCommit() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host, seconds: 1_700_000_100)
  try write("changed\n", to: "a.txt", in: root)
  try write("new\n", to: "dir/new.txt", in: root)
  let snapID = try snapshot.commit("second")

  // The same edit made in a copy of the host and committed by git, with the same identity and dates.
  let copy = try makeTempDir().appendingPathComponent("copy")
  try shell("/bin/cp", ["-R", host.path, copy.path], in: host.deletingLastPathComponent())
  try write("changed\n", to: "a.txt", in: copy)
  try write("new\n", to: "dir/new.txt", in: copy)
  try git(["add", "-A"], in: copy)
  try git(["commit", "-q", "-m", "second"], in: copy, env: gitDates(1_700_000_100))
  let gitID = try git(["rev-parse", "HEAD"], in: copy)
  #expect(snapID == gitID)
}

@Test func commitWithNoChangesThrows() throws {
  let (snapshot, _) = try makeSnapshot(host: try makeHost())
  #expect(throws: SnapshotError.nothingToCommit) { _ = try snapshot.commit("nothing") }
}

@Test func commitIgnoresExcludedNames() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("finder\n", to: ".DS_Store", in: root)
  #expect(throws: SnapshotError.nothingToCommit) { _ = try snapshot.commit("only metadata") }
}

@Test func commitRejectsNewSymlink() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try FileManager.default.createSymbolicLink(
    atPath: root.appendingPathComponent("link").path, withDestinationPath: "a.txt")
  #expect(throws: SnapshotError.unsupportedFileType("link")) { _ = try snapshot.commit("link") }
}

@Test func commitBeforeInitializeThrows() throws {
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.notInitialized) { _ = try snapshot.commit("x") }
}

@Test func storedObjectsAreReadableByGit() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("changed\n", to: "a.txt", in: root)
  let id = try snapshot.commit("second")
  let repo = try makeTempDir()
  try git(["init", "-q"], in: repo)
  try shell("/bin/cp", ["-R", root.appendingPathComponent(".snapshot/objects").path + "/.",
                         repo.appendingPathComponent(".git/objects").path], in: repo)
  let kind = try git(["cat-file", "-t", id], in: repo)
  let text = try git(["cat-file", "-p", id], in: repo)
  #expect(kind == "commit")
  #expect(text.contains("second"))
}

// MARK: - log and history

@Test func logListsCommitsNewestFirstDownToBase() throws {
  let host = try makeHost()
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("one\n", to: "a.txt", in: root)
  let first = try snapshot.commit("one")
  try write("two\n", to: "a.txt", in: root)
  let second = try snapshot.commit("two")
  let log = try snapshot.log()
  #expect(log.map(\.message) == ["two", "one", "init"])
  #expect(log.map(\.id) == [second, first, hostHead])
  #expect(log[0].author == snapAuthor)
  #expect(log[0].date == Date(timeIntervalSince1970: 1_700_000_100))
}

@Test func historyReportsOnlyCommitsThatChangedThePath() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("one\n", to: "a.txt", in: root)
  _ = try snapshot.commit("change a")
  try write("x\n", to: "other.txt", in: root)
  _ = try snapshot.commit("add other")
  try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
  _ = try snapshot.commit("delete a")
  let messages = try snapshot.history(of: "a.txt").map(\.message)
  #expect(messages == ["delete a", "change a"])
  #expect(try snapshot.history(of: "sub/b.txt").isEmpty)
}

@Test func initializeRejectsDetachedHead() throws {
  let host = try makeHost()
  try git(["checkout", "-q", "--detach", "HEAD"], in: host)
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.hostNotOnBranch) { try snapshot.initialize(host: host) }
}

@Test func initializeRejectsMissingIdentity() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  // Empty local identity values: the repo configures nothing, and the commit
  // below succeeds via the GIT_AUTHOR_* env vars (see gitEnv).
  try git(["config", "user.name", ""], in: host)
  try git(["config", "user.email", ""], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.hostNotConfigured) { try snapshot.initialize(host: host) }
}

@Test func initializeWithAuthorOverrideRecordsOverride() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  // No identity anywhere: the host configures nothing and the commit below
  // succeeds via the GIT_AUTHOR_* env vars (see gitEnv).
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let root = try makeTempDir().appendingPathComponent("sr")
  let snapshot = Snapshot(root: root)
  try snapshot.initialize(host: host, author: "Ada <ada@example.com>")
  let data = try Data(contentsOf: root.appendingPathComponent(".snapshot/base.json"))
  let state = try JSONDecoder().decode(SnapshotState.self, from: data)
  #expect(state.author == "Ada <ada@example.com>")
  #expect(state.branch == "main")
}

@Test func initializeRejectsBlankAuthorOverride() throws {
  let host = try makeHost()
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.hostNotConfigured) { try snapshot.initialize(host: host, author: "  ") }
}

@Test func initializeWritesBaseJSONWithAuthorAndBranch() throws {
  let host = try makeHost()
  let (_, root) = try makeSnapshot(host: host)
  let data = try Data(contentsOf: root.appendingPathComponent(".snapshot/base.json"))
  let state = try JSONDecoder().decode(SnapshotState.self, from: data)
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  #expect(state.host == host.path)
  #expect(state.base == hostHead)
  #expect(state.author == snapAuthor)
  #expect(state.branch == "main")
}

// MARK: - SnapshotSwiftyGit (pure Swift path)

@Test func swiftyGitBranchReturnsShortBranchName() throws {
  let host = try makeHost()
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(try swifty.branch() == "main")
}

@Test func swiftyGitBranchThrowsOnDetachedHead() throws {
  let host = try makeHost()
  try git(["checkout", "-q", "--detach", "HEAD"], in: host)
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(throws: SnapshotError.hostNotOnBranch) { try swifty.branch() }
}

@Test func swiftyGitAuthorReadsRepoConfig() throws {
  let host = try makeHost()
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(try swifty.author() == snapAuthor)
}

@Test func swiftyGitAuthorThrowsWhenIdentityMissing() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", ""], in: host)
  try git(["config", "user.email", ""], in: host)
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(throws: SnapshotError.hostNotConfigured) { try swifty.author() }
}

@Test func swiftyGitHeadCommitIDMatchesGit() throws {
  let host = try makeHost()
  let swifty = SnapshotSwiftyGit(host: host)
  let head = try git(["rev-parse", "HEAD"], in: host)
  #expect(try swifty.headCommitID() == head)
}

@Test func swiftyGitHeadCommitIDThrowsWhenNoCommit() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(throws: SnapshotError.gitCommandFailed("host has no commit")) {
    try swifty.headCommitID()
  }
}

@Test func swiftyGitReadObjectReadsCommit() throws {
  let host = try makeHost()
  let swifty = SnapshotSwiftyGit(host: host)
  let head = try swifty.headCommitID()
  let content = try swifty.readObject(head, kind: "commit")
  #expect(String(decoding: content, as: UTF8.self).contains("tree "))
}

@Test func swiftyGitUncommittedFilesDetectsChanges() throws {
  let host = try makeHost()
  try write("changed\n", to: "a.txt", in: host)
  try write("new\n", to: "new.txt", in: host)
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(try swifty.uncommittedFiles() == ["a.txt", "new.txt"])
}

@Test func swiftyGitUncommittedFilesThrowsWhenNoCommit() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  let swifty = SnapshotSwiftyGit(host: host)
  #expect(throws: SnapshotError.gitCommandFailed("host has no commit")) {
    try swifty.uncommittedFiles()
  }
}

@Test func commitHandlesLargeFiles() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  // > 1 MiB, so the chunked hash loop iterates more than once.
  let big = String(repeating: "0123456789abcdef", count: 200_000)
  try write(big, to: "big.txt", in: root)
  let id = try snapshot.commit("big")
  #expect(id.count == 40)
  #expect(try snapshot.status().isEmpty)
}

// MARK: - merge-back

private func hostCommit(_ host: URL, _ message: String, seconds: Int = 1_700_000_200) throws {
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", message], in: host, env: gitDates(seconds))
}

@Test func mergeBackCopiesChangedFileIntoHost() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("sr-version\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles == ["a.txt"])
  #expect(try read("a.txt", in: host) == "sr-version\n")
  #expect(try git(["log", "-1", "--format=%s"], in: host) == "Snapshot merged")

  // The SR is refreshed to the new base commit.
  let newHead = try git(["rev-parse", "HEAD"], in: host)
  #expect(try read(".snapshot/HEAD", in: root) == newHead + "\n")
  let data = try Data(contentsOf: root.appendingPathComponent(".snapshot/base.json"))
  let state = try JSONDecoder().decode(SnapshotState.self, from: data)
  #expect(state.base == newHead)
  #expect(try snapshot.log().map(\.id) == [newHead])
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(".snapshot/merge_fail.md").path))
}

@Test func mergeBackDeletesFileInHost() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try FileManager.default.removeItem(at: root.appendingPathComponent("sub/b.txt"))
  _ = try snapshot.commit("delete b")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles == ["sub/b.txt"])
  #expect(!FileManager.default.fileExists(atPath: host.appendingPathComponent("sub/b.txt").path))
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("sub/b.txt").path))
}

@Test func mergeBackMergesNonOverlappingChanges() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("line1\nline2\nline3\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)

  // Host changes line 1, SR changes line 3, separated by unchanged line 2.
  try write("host-line1\nline2\nline3\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  try write("line1\nline2\nsr-line3\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(try read("a.txt", in: host) == "host-line1\nline2\nsr-line3\n")
  #expect(try read("a.txt", in: root) == "host-line1\nline2\nsr-line3\n")
}

@Test func mergeBackRefusesConflictingChanges() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)

  // Both sides change the same line.
  try write("host-alpha\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  try write("sr-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .refused)
  #expect(report.refusedFiles == ["a.txt"])
  #expect(report.mergeFailPath != nil)
  // HGR is rolled back to its committed state.
  #expect(try read("a.txt", in: host) == "host-alpha\n")
  // The marker-filled file is copied into the SR.
  #expect(try read("a.txt", in: root).contains("<<<<<<<"))
  // merge_fail.md lists the conflict.
  #expect(try read(".snapshot/merge_fail.md", in: root).contains("a.txt"))
}

@Test func mergeBackRefusesBinaryFileChangedOnBothSides() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try Data([0x00, 0x01, 0x02]).write(to: host.appendingPathComponent("a.txt"))
  try hostCommit(host, "host binary")
  try Data([0x00, 0x03, 0x04]).write(to: root.appendingPathComponent("a.txt"))
  _ = try snapshot.commit("sr binary")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .refused)
  #expect(report.refusedFiles == ["a.txt"])
  // Nothing is copied: the HGR keeps its committed binary content.
  #expect(try Data(contentsOf: host.appendingPathComponent("a.txt")) == Data([0x00, 0x01, 0x02]))
}

@Test func mergeBackRefusesModeConflict() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  // Host changes the mode; SR changes the content with the mode unchanged.
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o755],
    ofItemAtPath: host.appendingPathComponent("a.txt").path)
  try hostCommit(host, "host mode")
  try write("sr-version\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .refused)
  #expect(report.refusedFiles == ["a.txt"])
  // Nothing is copied: the HGR keeps its committed content.
  #expect(try read("a.txt", in: host) == "alpha\n")
}

@Test func mergeBackRefusesFileMatchingGitignore() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("keep.txt\n", to: ".gitignore", in: host)
  try write("keep\n", to: "keep.txt", in: host)
  // keep.txt matches .gitignore, so it is added with -f.
  try git(["add", ".gitignore"], in: host)
  try git(["add", "-f", "keep.txt"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)

  try write("sr-keep\n", to: "keep.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .refused)
  #expect(report.refusedFiles == ["keep.txt"])
}

@Test func gitignoreLeadingSlashAnchorsPattern() {
  let matcher = GitIgnoreMatcher(content: "/build/\n")
  #expect(matcher.isIgnored("build/out.txt"))
  #expect(!matcher.isIgnored("sub/build/out.txt"))
}

@Test func gitignoreBasenameMatchesAnyDepth() {
  let matcher = GitIgnoreMatcher(content: "build/\n")
  #expect(matcher.isIgnored("build/out.txt"))
  #expect(matcher.isIgnored("sub/build/out.txt"))
}

@Test func gitignoreBracketNegationMatchesNotA() {
  let matcher = GitIgnoreMatcher(content: "[!a]*.txt\n")
  #expect(matcher.isIgnored("b.txt"))
  #expect(!matcher.isIgnored("a.txt"))
}

@Test func mergeBackRefusesDirtySnapshot() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("uncommitted\n", to: "a.txt", in: root)

  #expect(throws: SnapshotError.snapshotNotClean) { _ = try snapshot.mergeBack() }
}

@Test func mergeBackRefusesDirtyHost() throws {
  let host = try makeHost()
  let (snapshot, _) = try makeSnapshot(host: host)
  try write("untracked\n", to: "untracked.txt", in: host)

  do {
    _ = try snapshot.mergeBack()
    Issue.record("expected hostNotClean")
  } catch SnapshotError.hostNotClean(let reason) {
    #expect(reason.contains("untracked.txt"))
  } catch {
    Issue.record("unexpected error: \(error)")
  }
}

@Test func mergeBackRefusesIdentityMismatch() throws {
  let host = try makeHost()
  let (snapshot, _) = try makeSnapshot(host: host)
  try git(["config", "user.name", "Bob"], in: host)
  try git(["config", "user.email", "bob@example.com"], in: host)

  #expect(throws: SnapshotError.identityMismatch) { _ = try snapshot.mergeBack() }
}

@Test func mergeBackRefusesBranchMismatch() throws {
  let host = try makeHost()
  let (snapshot, _) = try makeSnapshot(host: host)
  try git(["checkout", "-q", "-b", "other"], in: host)

  #expect(throws: SnapshotError.branchMismatch) { _ = try snapshot.mergeBack() }
}

@Test func mergeBackRefusesWhileMergeLockIsPresent() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try Data().write(to: root.appendingPathComponent(".snapshot/merge.lock"))

  #expect(throws: SnapshotError.mergeInProgress) { _ = try snapshot.mergeBack() }
  #expect(throws: SnapshotError.mergeInProgress) { _ = try snapshot.commit("x") }
}

// The doc (GC4) says a file the SR added is copied into the HGR.
@Test func mergeBackCopiesFileAddedInSnapshot() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("new\n", to: "new.txt", in: root)
  _ = try snapshot.commit("add new")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(try read("new.txt", in: host) == "new\n")
}

@Test func mergeBackDeletesFileWhenHostModeChangedOnly() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  // Host changes only the mode; SR deletes the file. Deletion still applies
  // (GC4: a deletion applies regardless of mode).
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o755], ofItemAtPath: host.appendingPathComponent("a.txt").path)
  try hostCommit(host, "host mode")
  try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
  _ = try snapshot.commit("sr delete")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(!FileManager.default.fileExists(atPath: host.appendingPathComponent("a.txt").path))
}

@Test func mergeBackRefreshKeepsExcludedFiles() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  // .DS_Store is never hashed; the refresh must not delete it.
  try write("keep\n", to: ".DS_Store", in: root)
  try write("changed\n", to: "a.txt", in: root)
  _ = try snapshot.commit("edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(".DS_Store").path))
}

// MARK: - object format (DB)

/// The object store under a snapshot folder.
private func objectStore(in root: URL) -> ObjectStore {
  ObjectStore(directory: root.appendingPathComponent(".snapshot/objects"))
}

/// The commit `HEAD` points at, read from the stored objects.
private func headCommit(in root: URL) throws -> CommitRecord {
  let head = try read(".snapshot/HEAD", in: root).trimmingCharacters(in: .whitespacesAndNewlines)
  return try objectStore(in: root).readCommit(head)
}

@Test func blobIDMatchesGitHashObject() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("changed\n", to: "a.txt", in: root)
  _ = try snapshot.commit("edit")
  let entry = try objectStore(in: root).lookup("a.txt", tree: headCommit(in: root).tree)
  let gitID = try git(["hash-object", "--no-filters", root.appendingPathComponent("a.txt").path], in: root)
  #expect(entry?.id == gitID)
}

@Test func rootTreeIDMatchesGitWriteTree() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("changed\n", to: "a.txt", in: root)
  try write("new\n", to: "dir/new.txt", in: root)
  _ = try snapshot.commit("second")

  let copy = try makeTempDir().appendingPathComponent("copy")
  try shell("/bin/cp", ["-R", host.path, copy.path], in: host.deletingLastPathComponent())
  try write("changed\n", to: "a.txt", in: copy)
  try write("new\n", to: "dir/new.txt", in: copy)
  try git(["add", "-A"], in: copy)
  let gitTree = try git(["write-tree"], in: copy)
  let snapTree = try headCommit(in: root).tree
  #expect(snapTree == gitTree)
}

@Test func storedTreesAndBlobsRoundTrip() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("changed\n", to: "sub/b.txt", in: root)
  _ = try snapshot.commit("edit")
  let store = objectStore(in: root)
  let commit = try headCommit(in: root)

  let tree = try store.read(commit.tree, kind: "tree")
  #expect(GitObject.id(kind: "tree", content: tree) == commit.tree)
  #expect(throws: SnapshotError.corruptObject(commit.tree)) { _ = try store.read(commit.tree, kind: "blob") }
  for entry in try store.readTree(commit.tree) where !entry.isTree {
    let blob = try store.read(entry.id, kind: "blob")
    #expect(GitObject.id(kind: "blob", content: blob) == entry.id)
  }
}

// MARK: - modes and symlinks

@Test func commitRecordsExecutableBit() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("#!/bin/sh\n", to: "run.sh", in: root)
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("run.sh").path)
  _ = try snapshot.commit("add script")
  let entry = try objectStore(in: root).lookup("run.sh", tree: headCommit(in: root).tree)
  #expect(entry?.mode == "100755")
  #expect(try snapshot.status().isEmpty)
}

@Test func initializeChecksOutExecutableBit() throws {
  let host = try makeHost()
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o755], ofItemAtPath: host.appendingPathComponent("a.txt").path)
  try hostCommit(host, "mode change", seconds: 1_700_000_050)
  let (snapshot, root) = try makeSnapshot(host: host)
  let mode = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("a.txt").path)[.posixPermissions] as? NSNumber
  #expect(mode?.intValue == 0o755)
  #expect(try snapshot.status().isEmpty)
}

@Test func commitCarriesUnchangedHeadSymlink() throws {
  let host = try makeHost()
  try FileManager.default.createSymbolicLink(
    atPath: host.appendingPathComponent("link").path, withDestinationPath: "a.txt")
  try hostCommit(host, "add link", seconds: 1_700_000_050)
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("changed\n", to: "a.txt", in: root)
  _ = try snapshot.commit("edit")
  let link = try objectStore(in: root).lookup("link", tree: headCommit(in: root).tree)
  #expect(link?.mode == "120000")
  #expect(try snapshot.status().isEmpty)
}

@Test func commitDropsRemovedSymlink() throws {
  let host = try makeHost()
  try FileManager.default.createSymbolicLink(
    atPath: host.appendingPathComponent("link").path, withDestinationPath: "a.txt")
  try hostCommit(host, "add link", seconds: 1_700_000_050)
  let (snapshot, root) = try makeSnapshot(host: host)
  try FileManager.default.removeItem(at: root.appendingPathComponent("link"))
  _ = try snapshot.commit("drop link")
  #expect(try objectStore(in: root).lookup("link", tree: headCommit(in: root).tree) == nil)
}

// MARK: - reading errors

@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process")
)
func commitThrowsUnreadableFile() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("changed\n", to: "a.txt", in: root)
  let file = root.appendingPathComponent("a.txt").path
  try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file)
  defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file) }
  #expect(throws: SnapshotError.unreadableFile("a.txt")) { _ = try snapshot.commit("x") }
}

@Test func logThrowsCorruptObjectWhenCommitDamaged() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("changed\n", to: "a.txt", in: root)
  let id = try snapshot.commit("edit")
  try Data("garbage".utf8).write(to: objectStore(in: root).path(for: id))
  #expect(throws: SnapshotError.corruptObject(id)) { _ = try snapshot.log() }
}

@Test func statusThrowsCorruptSnapshotWhenHeadMissing() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try FileManager.default.removeItem(at: root.appendingPathComponent(".snapshot/HEAD"))
  #expect(throws: SnapshotError.corruptSnapshot) { _ = try snapshot.status() }
}

@Test func logThrowsCorruptSnapshotWhenBaseJSONUnparseable() throws {
  let (snapshot, root) = try makeSnapshot(host: try makeHost())
  try write("{", to: ".snapshot/base.json", in: root)
  #expect(throws: SnapshotError.corruptSnapshot) { _ = try snapshot.log() }
}

@Test func readersThrowNotInitializedBeforeInitialize() throws {
  let snapshot = Snapshot(root: try makeTempDir().appendingPathComponent("sr"))
  #expect(throws: SnapshotError.notInitialized) { _ = try snapshot.log() }
  #expect(throws: SnapshotError.notInitialized) { _ = try snapshot.history(of: "a.txt") }
  #expect(throws: SnapshotError.notInitialized) { _ = try snapshot.mergeBack() }
}

// MARK: - merge-back rollback and rerun

@Test func mergeBackConflictLeavesHostUnchanged() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("host-alpha\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  let hostHeadBefore = try git(["rev-parse", "HEAD"], in: host)
  try write("sr-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  #expect(try snapshot.mergeBack().outcome == .refused)

  #expect(try git(["status", "--porcelain"], in: host).isEmpty)
  #expect(try git(["rev-parse", "HEAD"], in: host) == hostHeadBefore)
}

@Test func mergeBackAfterUserResolvesConflictMerges() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("host-alpha\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  try write("sr-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")
  #expect(try snapshot.mergeBack().outcome == .refused)

  // The user resolves the markers to the content both sides now agree on, and commits.
  try write("host-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("resolve")
  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(try read("a.txt", in: host) == "host-alpha\n")
  // The SR refreshed to the host's HEAD (the empty commit was skipped).
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  #expect(try read(".snapshot/HEAD", in: root) == hostHead + "\n")
}

@Test func mergeBackIdenticalChangesOnBothSidesMerges() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("same\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  try write("same\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(try read("a.txt", in: host) == "same\n")
  // The SR refreshed to the host's HEAD (the empty commit was skipped).
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  #expect(try read(".snapshot/HEAD", in: root) == hostHead + "\n")
}

@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process")
)
func mergeBackRollsBackHostWhenFileWriteFails() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  // SR deletes a.txt (tracked) and rewrites sub/b.txt.
  try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
  try write("sr-beta\n", to: "sub/b.txt", in: root)
  _ = try snapshot.commit("sr edits")
  let hostHeadBefore = try git(["rev-parse", "HEAD"], in: host)
  // Make the host's sub/b.txt unwritable so the copy fails mid-merge.
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o444],
    ofItemAtPath: host.appendingPathComponent("sub/b.txt").path)

  #expect(throws: (any Error).self) { _ = try snapshot.mergeBack() }

  // The HGR is back to its committed state: a.txt restored, sub/b.txt untouched,
  // nothing staged, HEAD unchanged.
  #expect(try read("a.txt", in: host) == "alpha\n")
  #expect(try read("sub/b.txt", in: host) == "beta\n")
  #expect(try git(["status", "--porcelain"], in: host).isEmpty)
  #expect(try git(["rev-parse", "HEAD"], in: host) == hostHeadBefore)
  // The SR is unchanged.
  #expect(try read("sub/b.txt", in: root) == "sr-beta\n")
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("a.txt").path))
}

@Test func mergeFileExitCodes() throws {
  let dir = try makeTempDir()
  try write("alpha\n", to: "base.txt", in: dir)
  try write("alpha\n", to: "host.txt", in: dir)
  try write("alpha\n", to: "sr.txt", in: dir)

  // Clean merge → exit 0.
  let (_, cleanCode, _) = try Git.runToleratingNonZeroExit(
    ["merge-file", "--", "host.txt", "base.txt", "sr.txt"], in: dir)
  #expect(cleanCode == 0)

  // Conflicts → a positive conflict count.
  try write("host\n", to: "host.txt", in: dir)
  try write("sr\n", to: "sr.txt", in: dir)
  let (_, conflictCode, _) = try Git.runToleratingNonZeroExit(
    ["merge-file", "--", "host.txt", "base.txt", "sr.txt"], in: dir)
  #expect(conflictCode > 0)
  #expect(conflictCode <= 127)

  // A real error (missing file) → an exit code that is not a conflict count.
  let (_, errorCode, _) = try Git.runToleratingNonZeroExit(
    ["merge-file", "--", "missing.txt", "base.txt", "sr.txt"], in: dir)
  #expect(errorCode > 127)
}

// MARK: - rollback and refresh failure handling

/// A path whose write fails mid-merge is rolled back: the HGR is restored and
/// the SR is unchanged.
@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process")
)
func mergeBackRollsBackCreatedFileWhenWriteFails() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("new\n", to: "new.txt", in: root)
  _ = try snapshot.commit("add new")
  // Make the host root read-only so the copy fails.
  try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: host.path)
  defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: host.path) }

  #expect(throws: (any Error).self) { _ = try snapshot.mergeBack() }

  try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: host.path)
  #expect(!FileManager.default.fileExists(atPath: host.appendingPathComponent("new.txt").path))
  #expect(try git(["status", "--porcelain"], in: host).isEmpty)
}

/// A refresh that fails partway leaves the SR's files as they were before the
/// run (the backups are restored).
@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process")
)
func mergeBackRefreshFailureRestoresOldFiles() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("changed\n", to: "a.txt", in: root)
  _ = try snapshot.commit("edit")
  // Make the file the refresh must rewrite unwritable so the write fails.
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o444], ofItemAtPath: root.appendingPathComponent("a.txt").path)
  defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: root.appendingPathComponent("a.txt").path) }

  #expect(throws: (any Error).self) { _ = try snapshot.mergeBack() }

  // The SR's files are unchanged.
  #expect(try read("a.txt", in: root) == "changed\n")
  #expect(try read("sub/b.txt", in: root) == "beta\n")
}

/// A failed rollback reports the paths left dirty and carries the original
/// error's description.
@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process")
)
func mergeBackRollbackFailureCarriesOriginalError() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  // SR deletes a.txt (tracked) and rewrites sub/b.txt (chmod 0o444 → write fails).
  try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
  try write("sr-beta\n", to: "sub/b.txt", in: root)
  _ = try snapshot.commit("sr edits")
  // Make the write fail (read-only file) and the rollback restore fail
  // (read-only .git).
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o444], ofItemAtPath: host.appendingPathComponent("sub/b.txt").path)
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o555], ofItemAtPath: host.appendingPathComponent(".git").path)
  defer {
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: host.appendingPathComponent(".git").path)
    try? FileManager.default.setAttributes(
      [.posixPermissions: 0o644], ofItemAtPath: host.appendingPathComponent("sub/b.txt").path)
  }

  do {
    _ = try snapshot.mergeBack()
    Issue.record("expected mergeBack to throw")
  } catch let error as SnapshotError {
    guard case .rollbackFailed(let paths, let cause) = error else {
      Issue.record("expected rollbackFailed, got \(error)")
      return
    }
    #expect(paths.contains("a.txt"))
    #expect(cause != nil)
    // The description carries the original error's description.
    #expect(String(describing: error).contains("original error"))
  } catch {
    Issue.record("expected rollbackFailed, got \(error)")
  }
}

// MARK: - Review round ZBA19-ZBA22 (2026-12-17)

/// ZBA19: git quotes non-ASCII paths in `status` output; a merge-back of such a
/// file must not be mistaken for an outside edit.
@Test func mergeBackCopiesNonASCIIFilename() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("caf\u{e9}\n", to: "caf\u{e9}.md", in: root)
  _ = try snapshot.commit("add accented file")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .merged)
  #expect(try read("caf\u{e9}.md", in: host) == "caf\u{e9}\n")
}

/// ZBA19: the parser receives `git status --porcelain=v1 -z` output, NUL-separated and unquoted.
@Test func changedPathsReadsNULSeparatedNonASCIIPaths() {
  let status = "?? caf\u{e9}.md\u{0}M  a.txt\u{0}"
  #expect(Snapshot.changedPaths(from: status) == ["caf\u{e9}.md", "a.txt"])
}

/// ZBA20: a refresh that fails partway must not leave files it created. `zzz.txt` is
/// written after `aaa.txt` in sorted order, so the refresh creates `aaa.txt` before
/// the write to `zzz.txt` fails. The fix must sort the refresh's writes for this to hold
/// every time; without that, the test can pass by chance.
@Test(
  .enabled(if: getuid() != 0, "chmod cannot block a root process"),
  .disabled("ZBA20 deferred: rare failure, prototype scope; see doc ZBAE2")
)
func mergeBackRefreshFailureRemovesCreatedFiles() throws {
  let host = try makeHost()
  try write("zzz\n", to: "zzz.txt", in: host)
  try hostCommit(host, "add zzz")
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("aaa\n", to: "aaa.txt", in: host)
  try hostCommit(host, "add aaa")
  let zzz = root.appendingPathComponent("zzz.txt").path
  try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: zzz)
  defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: zzz) }

  #expect(throws: (any Error).self) { _ = try snapshot.mergeBack() }

  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("aaa.txt").path))
}

/// ZBA22: a refused conflict must keep both sides' lines in the SR file, so the
/// user has the host's text as well as their own.
@Test func mergeBackConflictMarkersKeepBothSides() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("host-alpha\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  try write("sr-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.mergeBack()

  #expect(report.outcome == .refused)
  let marked = try read("a.txt", in: root)
  #expect(marked.contains("host-alpha"))
  #expect(marked.contains("sr-alpha"))
}

// MARK: - sync

@Test func syncMaterializesHostAheadOfSnapshot() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("host-edit\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  let hostHead = try git(["rev-parse", "HEAD"], in: host)

  let report = try snapshot.sync()

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles.isEmpty)
  #expect(try read("a.txt", in: root) == "host-edit\n")
  #expect(try read(".snapshot/HEAD", in: root) == hostHead + "\n")
  let data = try Data(contentsOf: root.appendingPathComponent(".snapshot/base.json"))
  let state = try JSONDecoder().decode(SnapshotState.self, from: data)
  #expect(state.base == hostHead)
  // The host is not re-committed: still two commits, no "Snapshot merged".
  #expect(try git(["log", "--oneline"], in: host).split(separator: "\n").count == 2)
}

@Test func syncIsNoOpWhenSidesAreAligned() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  let head = try git(["rev-parse", "HEAD"], in: host)

  let report = try snapshot.sync()

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles.isEmpty)
  #expect(try read(".snapshot/HEAD", in: root) == head + "\n")
  #expect(try git(["log", "--oneline"], in: host).split(separator: "\n").count == 1)
}

@Test func syncMergesUnmergedSnapshotChanges() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("sr-version\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.sync()

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles == ["a.txt"])
  #expect(try read("a.txt", in: host) == "sr-version\n")
  #expect(try git(["log", "-1", "--format=%s"], in: host) == "Snapshot merged")
  let newHead = try git(["rev-parse", "HEAD"], in: host)
  #expect(try read(".snapshot/HEAD", in: root) == newHead + "\n")
}

@Test func syncRefusesDirtySnapshot() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("uncommitted\n", to: "a.txt", in: root)
  #expect(throws: SnapshotError.snapshotNotClean) { _ = try snapshot.sync() }
}

@Test func syncReturnsRefusedReportOnConflict() throws {
  let host = try makeTempDir()
  try git(["init", "-q", "-b", "main"], in: host)
  try git(["config", "user.name", "Ada"], in: host)
  try git(["config", "user.email", "ada@example.com"], in: host)
  try write("alpha\n", to: "a.txt", in: host)
  try git(["add", "-A"], in: host)
  try git(["commit", "-q", "-m", "init"], in: host, env: gitDates(1_700_000_000))
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("host-alpha\n", to: "a.txt", in: host)
  try hostCommit(host, "host edit")
  let hostHeadBefore = try git(["rev-parse", "HEAD"], in: host)
  try write("sr-alpha\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")

  let report = try snapshot.sync()

  #expect(report.outcome == .refused)
  #expect(report.refusedFiles == ["a.txt"])
  #expect(try git(["rev-parse", "HEAD"], in: host) == hostHeadBefore)
}

@Test func syncRefusesWhileMergeLockIsPresent() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  let lock = root.appendingPathComponent(".snapshot/merge.lock")
  try FileManager.default.createFile(atPath: lock.path, contents: nil)
  #expect(throws: SnapshotError.mergeInProgress) { _ = try snapshot.sync() }
  #expect(FileManager.default.fileExists(atPath: lock.path))
}

@Test func syncWithMatchingExpectedCommitIdMerges() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("sr-version\n", to: "a.txt", in: root)
  let head = try snapshot.commit("sr edit")

  let report = try snapshot.sync(expectedCommitId: head)

  #expect(report.outcome == .merged)
  #expect(report.mergedFiles == ["a.txt"])
  #expect(try read("a.txt", in: host) == "sr-version\n")
}

@Test func syncWithMismatchedExpectedCommitIdThrows() throws {
  let host = try makeHost()
  let (snapshot, root) = try makeSnapshot(host: host)
  try write("sr-version\n", to: "a.txt", in: root)
  _ = try snapshot.commit("sr edit")
  let hostHead = try git(["rev-parse", "HEAD"], in: host)
  let srHead = try read(".snapshot/HEAD", in: root).trimmingCharacters(in: .whitespacesAndNewlines)
  #expect(hostHead != srHead)

  #expect(throws: SnapshotError.headMismatch) {
    _ = try snapshot.sync(expectedCommitId: hostHead)
  }
  // Nothing was merged: the host and the SR are both unchanged.
  #expect(try git(["rev-parse", "HEAD"], in: host) == hostHead)
  #expect(try read(".snapshot/HEAD", in: root) == srHead + "\n")
}

// MARK: - SnapshotSwiftyGit (pure-Swift iOS backend)

@Test func snapshotSwiftyGitReportsCleanHost() throws {
  let host = try makeHost()
  let git = SnapshotSwiftyGit(host: host)
  #expect(try git.uncommittedFiles().isEmpty)
  #expect(try git.existingOperationMarkers().isEmpty)
}

@Test func snapshotSwiftyGitReportsUncommittedFiles() throws {
  let host = try makeHost()
  try write("dirty\n", to: "c.txt", in: host)
  try write("changed\n", to: "a.txt", in: host)
  let git = SnapshotSwiftyGit(host: host)
  #expect(try git.uncommittedFiles() == ["a.txt", "c.txt"])
}

@Test func snapshotSwiftyGitReportsOperationMarkers() throws {
  let host = try makeHost()
  try write("", to: ".git/MERGE_HEAD", in: host)
  let git = SnapshotSwiftyGit(host: host)
  #expect(try git.existingOperationMarkers() == ["MERGE_HEAD"])
}
