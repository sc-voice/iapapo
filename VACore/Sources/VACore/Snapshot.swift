import Compression
import CryptoKit
import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Errors thrown by `Snapshot`. Each case has a human-readable description.
public enum SnapshotError: Error, Equatable, CustomStringConvertible {
  case notInitialized
  case nothingToCommit
  case hostNotRepository
  case hostNotClean
  case hostNotOnBranch
  case hostNotConfigured
  case identityMismatch
  case branchMismatch
  case rootNotEmpty
  case rootOverlapsHost
  case unsupportedFileType(String)
  case fileChangedDuringRead(String)
  case unreadableFile(String)
  case corruptObject(String)
  case corruptSnapshot
  case gitCommandFailed(String)
  case snapshotNotClean
  case mergeInProgress
  case outsideEdit(String)
  case rollbackFailed(paths: [String], cause: String? = nil)

  public var description: String {
    switch self {
    case .notInitialized: "No snapshot here. Run initialize(host:) first."
    case .nothingToCommit: "Nothing to commit: the folder matches HEAD."
    case .hostNotRepository: "The host is not a git repository."
    case .hostNotClean: "The host has uncommitted or untracked changes, or an operation in progress."
    case .hostNotOnBranch: "The host is not on a named branch (detached HEAD)."
    case .hostNotConfigured: "The host has no configured identity (user.name/user.email)."
    case .identityMismatch: "The host's identity differs from the snapshot's author."
    case .branchMismatch: "The host's branch differs from the snapshot's recorded branch."
    case .rootNotEmpty: "The snapshot folder must be absent or empty."
    case .rootOverlapsHost: "The snapshot folder must not overlap the host repository."
    case .unsupportedFileType(let path): "Unsupported file type: \(path)"
    case .fileChangedDuringRead(let path): "File changed while it was read: \(path)"
    case .unreadableFile(let path): "Cannot read file: \(path)"
    case .corruptObject(let id): "Stored object \(id) is corrupt."
    case .corruptSnapshot: "The .snapshot folder is partial or corrupt."
    case .gitCommandFailed(let message): "git failed: \(message)"
    case .snapshotNotClean: "The snapshot has uncommitted changes. Commit or discard them, then rerun merge-back."
    case .mergeInProgress: "A merge-back is already running. Remove .snapshot/merge.lock after confirming no run is active."
    case .outsideEdit(let path): "The host was edited during the merge: \(path)"
    case .rollbackFailed(let paths, let cause):
      "Rollback failed; manual cleanup needed for: \(paths.joined(separator: ", "))"
        + (cause.map { " (original error: \($0))" } ?? "")
    }
  }
}

/// A tracked file: its git mode (`100644`, `100755` or `120000`) and blob ID.
struct FileEntry: Equatable {
  let mode: String
  let id: String
}

/// One entry of a git tree object.
struct TreeEntry: Equatable {
  let mode: String
  let name: String
  let id: String

  /// True for a subtree (mode `40000`).
  var isTree: Bool { mode == "40000" }
}

/// A parsed commit object. `message` has no trailing newline.
struct CommitRecord {
  let id: String
  let tree: String
  let parent: String?
  let author: String
  let date: Date
  let message: String
}

/// Lowercase hex for a byte sequence.
func hexString<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
  bytes.map { String(format: "%02x", $0) }.joined()
}

/// Bytes for an even-length hex string.
func bytesFromHex(_ hex: String) -> [UInt8] {
  let chars = Array(hex.utf8)
  var out: [UInt8] = []
  var i = 0
  while i + 1 < chars.count {
    out.append(UInt8(String(decoding: chars[i...(i + 1)], as: UTF8.self), radix: 16) ?? 0)
    i += 2
  }
  return out
}

/// True for a 40-character lowercase hex object ID.
func isObjectID(_ text: String) -> Bool {
  text.count == 40 && text.allSatisfy { $0.isHexDigit && !$0.isUppercase }
}

/// Git's loose-object scheme: SHA-1 over `"<kind> <size>\0"` plus content.
enum GitObject {
  /// The object's bytes before compression: header plus content.
  static func raw(kind: String, content: Data) -> Data {
    var out = Data("\(kind) \(content.count)\0".utf8)
    out.append(content)
    return out
  }

  /// The object ID, computed without storing anything.
  static func id(kind: String, content: Data) -> String {
    var hasher = Insecure.SHA1()
    hasher.update(data: Data("\(kind) \(content.count)\0".utf8))
    hasher.update(data: content)
    return hexString(hasher.finalize())
  }
}

/// zlib framing around Apple's Compression codec, which emits raw deflate.
enum Zlib {
  /// Returns a zlib stream: header, raw deflate, Adler-32 of the input.
  static func deflate(_ raw: Data) throws -> Data {
    let input = [UInt8](raw)
    let capacity = input.count + input.count / 8 + 1024
    var output = [UInt8](repeating: 0, count: capacity)
    let scratch = UnsafeMutableRawPointer.allocate(
      byteCount: compression_encode_scratch_buffer_size(COMPRESSION_ZLIB), alignment: 16)
    defer { scratch.deallocate() }
    let written = output.withUnsafeMutableBufferPointer { dst in
      input.withUnsafeBufferPointer { src in
        compression_encode_buffer(
          dst.baseAddress!, capacity, src.baseAddress!, src.count, scratch, COMPRESSION_ZLIB)
      }
    }
    guard written > 0 else { throw SnapshotError.corruptSnapshot }
    let check = adler32(input)
    var framed: [UInt8] = [0x78, 0x9C]
    framed.append(contentsOf: output[..<written])
    framed.append(contentsOf: [UInt8(check >> 24), UInt8((check >> 16) & 0xFF),
                               UInt8((check >> 8) & 0xFF), UInt8(check & 0xFF)])
    return Data(framed)
  }

  /// Inverse of `deflate`. Throws if the header, stream or checksum is wrong.
  static func inflate(_ framed: Data) throws -> Data {
    let bytes = [UInt8](framed)
    guard bytes.count > 6, bytes[0] == 0x78 else { throw SnapshotError.corruptSnapshot }
    let body = Array(bytes[2..<(bytes.count - 4)])
    let expected = bytes.suffix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    let scratch = UnsafeMutableRawPointer.allocate(
      byteCount: compression_decode_scratch_buffer_size(COMPRESSION_ZLIB), alignment: 16)
    defer { scratch.deallocate() }
    // Decode just enough to read the header (kind and declared size), so the
    // full decode is bounded to what the object declares instead of doubling forever.
    var header = [UInt8](repeating: 0, count: 256)
    let headerWritten = header.withUnsafeMutableBufferPointer { dst in
      body.withUnsafeBufferPointer { src in
        compression_decode_buffer(
          dst.baseAddress!, 256, src.baseAddress!, src.count, scratch, COMPRESSION_ZLIB)
      }
    }
    guard headerWritten > 0 else { throw SnapshotError.corruptSnapshot }
    let headerBytes = Array(header[..<headerWritten])
    guard let nul = headerBytes.firstIndex(of: 0) else { throw SnapshotError.corruptSnapshot }
    let parts = String(decoding: headerBytes[..<nul], as: UTF8.self).split(separator: " ")
    guard parts.count == 2, let declared = Int(parts[1]), declared >= 0 else {
      throw SnapshotError.corruptSnapshot
    }
    // Decode exactly header + declared size, with a backstop cap.
    let total = (nul + 1) + declared
    guard total <= 1 << 30 else { throw SnapshotError.corruptSnapshot }
    var output = [UInt8](repeating: 0, count: total)
    let written = output.withUnsafeMutableBufferPointer { dst in
      body.withUnsafeBufferPointer { src in
        compression_decode_buffer(
          dst.baseAddress!, total, src.baseAddress!, src.count, scratch, COMPRESSION_ZLIB)
      }
    }
    guard written > 0 else { throw SnapshotError.corruptSnapshot }
    guard adler32(Array(output[..<written])) == expected else {
      throw SnapshotError.corruptSnapshot
    }
    return Data(output[..<written])
  }

  static func adler32(_ bytes: [UInt8]) -> UInt32 {
    var a: UInt32 = 1
    var b: UInt32 = 0
    var index = 0
    while index < bytes.count {
      let end = min(index + 1024, bytes.count)
      for i in index..<end {
        a += UInt32(bytes[i])
        b += a
      }
      a %= 65521
      b %= 65521
      index = end
    }
    return (b << 16) | a
  }
}

/// Git-format objects under `.snapshot/objects/`, one zlib-compressed file each.
struct ObjectStore {
  let directory: URL

  func path(for id: String) -> URL {
    directory
      .appendingPathComponent(String(id.prefix(2)))
      .appendingPathComponent(String(id.dropFirst(2)))
  }

  func exists(_ id: String) -> Bool {
    FileManager.default.fileExists(atPath: path(for: id).path)
  }

  /// Stores an object under `id` unless it is already present.
  func writeIfMissing(id: String, kind: String, content: Data) throws {
    guard !exists(id) else { return }
    let file = path(for: id)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Zlib.deflate(GitObject.raw(kind: kind, content: content)).write(to: file, options: .atomic)
  }

  /// Reads an object of `kind`, checking its header, size and ID.
  func read(_ id: String, kind: String) throws -> Data {
    guard let file = try? Data(contentsOf: path(for: id)),
          let raw = try? Zlib.inflate(file),
          let nul = raw.firstIndex(of: 0)
    else { throw SnapshotError.corruptObject(id) }
    let header = String(decoding: raw[..<nul], as: UTF8.self).split(separator: " ")
    let body = Data(raw[(nul + 1)...])
    guard header.count == 2, header[0] == kind, Int(header[1]) == body.count,
          hexString(Insecure.SHA1.hash(data: raw)) == id
    else { throw SnapshotError.corruptObject(id) }
    return body
  }

  func readTree(_ id: String) throws -> [TreeEntry] {
    try parseTree(read(id, kind: "tree"))
  }

  func readCommit(_ id: String) throws -> CommitRecord {
    try parseCommit(id: id, content: read(id, kind: "commit"))
  }

  /// Every file under a tree, keyed by path from the tree's root.
  func flatten(tree: String, prefix: String = "") throws -> [String: FileEntry] {
    var files: [String: FileEntry] = [:]
    for entry in try readTree(tree) {
      let path = prefix + entry.name
      if entry.isTree {
        files.merge(try flatten(tree: entry.id, prefix: path + "/")) { _, new in new }
      } else {
        files[path] = FileEntry(mode: entry.mode, id: entry.id)
      }
    }
    return files
  }

  /// The file at `path` in a tree, or nil if absent or a directory.
  func lookup(_ path: String, tree: String) throws -> FileEntry? {
    let parts = path.split(separator: "/").map(String.init)
    var current = tree
    for (index, part) in parts.enumerated() {
      guard let entry = try readTree(current).first(where: { $0.name == part }) else { return nil }
      if index == parts.count - 1 {
        return entry.isTree ? nil : FileEntry(mode: entry.mode, id: entry.id)
      }
      guard entry.isTree else { return nil }
      current = entry.id
    }
    return nil
  }
}

/// Encodes tree entries in git's order: names compare as if subtrees ended in `/`.
func encodeTree(_ entries: [TreeEntry]) -> Data {
  func sortKey(_ entry: TreeEntry) -> [UInt8] {
    Array((entry.isTree ? entry.name + "/" : entry.name).utf8)
  }
  var out = Data()
  for entry in entries.sorted(by: { sortKey($0).lexicographicallyPrecedes(sortKey($1)) }) {
    out.append(contentsOf: "\(entry.mode) \(entry.name)\0".utf8)
    out.append(contentsOf: bytesFromHex(entry.id))
  }
  return out
}

/// Parses a tree object's content into its entries.
func parseTree(_ content: Data) throws -> [TreeEntry] {
  let bytes = [UInt8](content)
  var entries: [TreeEntry] = []
  var start = 0
  while start < bytes.count {
    guard let space = bytes[start...].firstIndex(of: 0x20),
          let nul = bytes[(space + 1)...].firstIndex(of: 0),
          nul + 21 <= bytes.count
    else { throw SnapshotError.corruptSnapshot }
    entries.append(TreeEntry(
      mode: String(decoding: bytes[start..<space], as: UTF8.self),
      name: String(decoding: bytes[(space + 1)..<nul], as: UTF8.self),
      id: hexString(bytes[(nul + 1)..<(nul + 21)])))
    start = nul + 21
  }
  return entries
}

/// Encodes a commit with `+0000` times and a message that ends in a newline.
func encodeCommit(tree: String, parent: String?, author: String, seconds: Int, message: String) -> Data {
  var text = "tree \(tree)\n"
  if let parent { text += "parent \(parent)\n" }
  text += "author \(author) \(seconds) +0000\n"
  text += "committer \(author) \(seconds) +0000\n\n"
  text += message.hasSuffix("\n") ? message : message + "\n"
  return Data(text.utf8)
}

/// Parses a commit object's content.
func parseCommit(id: String, content: Data) throws -> CommitRecord {
  let text = String(decoding: content, as: UTF8.self)
  guard let split = text.range(of: "\n\n") else { throw SnapshotError.corruptSnapshot }
  var tree: String?
  var parent: String?
  var author = ""
  var seconds = 0
  for line in text[..<split.lowerBound].split(separator: "\n") {
    if line.hasPrefix("tree ") {
      tree = String(line.dropFirst(5))
    } else if line.hasPrefix("parent ") {
      parent = parent ?? String(line.dropFirst(7))
    } else if line.hasPrefix("author ") {
      let fields = line.dropFirst(7).split(separator: " ")
      guard fields.count >= 3, let time = Int(fields[fields.count - 2]) else {
        throw SnapshotError.corruptSnapshot
      }
      seconds = time
      author = fields.dropLast(2).joined(separator: " ")
    }
  }
  guard let tree else { throw SnapshotError.corruptSnapshot }
  var message = String(text[split.upperBound...])
  if message.hasSuffix("\n") { message.removeLast() }
  return CommitRecord(
    id: id, tree: tree, parent: parent, author: author,
    date: Date(timeIntervalSince1970: TimeInterval(seconds)), message: message)
}

#if os(macOS)

/// Holds a child process's stderr, filled by a background queue.
private final class GitStderr: @unchecked Sendable {
  private let lock = NSLock()
  private var data = Data()
  func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
  func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}

/// Runs git as a subprocess. git is never linked; the host is only read.
enum Git {
  /// Runs `git -C dir args` and returns stdout. Throws `gitCommandFailed` with git's stderr.
  static func run(_ args: [String], in dir: URL) throws -> String {
    let (output, code, stderr) = try runProcess(args, in: dir)
    guard code == 0 else {
      throw SnapshotError.gitCommandFailed(stderr)
    }
    return output
  }

  /// Runs `git -C dir args` and returns the output, exit code and stderr even when
  /// git exits non-zero. Used for `git merge-file`, which exits with the conflict
  /// count (0 = clean) when it leaves conflicts; the caller checks the exit code.
  static func runToleratingNonZeroExit(_ args: [String], in dir: URL) throws -> (output: String, code: Int32, stderr: String) {
    let (output, code, stderr) = try runProcess(args, in: dir)
    return (output, code, stderr)
  }

  private static func runProcess(_ args: [String], in dir: URL) throws -> (output: String, code: Int32, stderr: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git", "-C", dir.path] + args
    let stdout = Pipe()
    let stderrPipe = Pipe()
    process.standardOutput = stdout
    process.standardError = stderrPipe
    do {
      try process.run()
    } catch {
      throw SnapshotError.gitCommandFailed("cannot start git: \(error.localizedDescription)")
    }
    // Close the parent's copies of the child's ends, so reads see EOF when git exits.
    try? stdout.fileHandleForWriting.close()
    try? stderrPipe.fileHandleForWriting.close()
    // Drain stderr concurrently so git never blocks on a full pipe.
    let stderrFD = stderrPipe.fileHandleForReading.fileDescriptor
    let errorsBox = GitStderr()
    let stderrQueue = DispatchQueue(label: "snapshot.git-stderr")
    stderrQueue.async {
      var chunks = Data()
      var buffer = [UInt8](repeating: 0, count: 1 << 16)
      while true {
        let count = Darwin.read(stderrFD, &buffer, buffer.count)
        if count <= 0 { break }
        chunks.append(contentsOf: buffer[0..<count])
      }
      errorsBox.set(chunks)
    }
    let output = stdout.fileHandleForReading.readDataToEndOfFile()
    stderrQueue.sync { }
    process.waitUntilExit()
    let stderrMessage = String(decoding: errorsBox.get(), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return (String(decoding: output, as: UTF8.self), process.terminationStatus, stderrMessage)
  }
}

/// A long-running `git cat-file --batch` on the host. Reads objects only.
final class CatFileBatch {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private var buffer: [UInt8] = []
  private var position = 0

  init(host: URL) throws {
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git", "-C", host.path, "cat-file", "--batch"]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      throw SnapshotError.gitCommandFailed("cannot start git: \(error.localizedDescription)")
    }
    try? input.fileHandleForReading.close()
    try? output.fileHandleForWriting.close()
  }

  /// Reads one object by ID. It must be of `kind`.
  func read(_ id: String, kind: String) throws -> Data {
    try input.fileHandleForWriting.write(contentsOf: Data("\(id)\n".utf8))
    let header = try readLine().split(separator: " ")
    guard header.count == 3, header[0] == id, header[1] == kind, let size = Int(header[2]) else {
      throw SnapshotError.gitCommandFailed("git cat-file could not read \(id) as \(kind)")
    }
    let content = try readBytes(size)
    _ = try readBytes(1)
    return content
  }

  /// Ends the batch and waits for git to exit.
  func close() {
    try? input.fileHandleForWriting.close()
    process.waitUntilExit()
  }

  private func readLine() throws -> String {
    while true {
      if let end = buffer[position...].firstIndex(of: 0x0A) {
        let line = String(decoding: buffer[position..<end], as: UTF8.self)
        position = end + 1
        return line
      }
      try fill()
    }
  }

  private func readBytes(_ count: Int) throws -> Data {
    while buffer.count - position < count { try fill() }
    let data = Data(buffer[position..<(position + count)])
    position += count
    if position > 1 << 20 {
      buffer.removeFirst(position)
      position = 0
    }
    return data
  }

  /// Appends whatever git has written so far. POSIX `read` returns as soon as any bytes
  /// are available; `FileHandle.read(upToCount:)` waits for the whole count and would hang.
  private func fill() throws {
    var chunk = [UInt8](repeating: 0, count: 1 << 16)
    let count = Darwin.read(output.fileHandleForReading.fileDescriptor, &chunk, chunk.count)
    guard count > 0 else {
      throw SnapshotError.gitCommandFailed("git cat-file ended early")
    }
    buffer.append(contentsOf: chunk[0..<count])
  }
}

#else

// git subprocesses are not available off macOS. The snapshot's host is a macOS repository.
enum Git {
  static func run(_ args: [String], in dir: URL) throws -> String {
    throw SnapshotError.gitCommandFailed("git is only available on macOS")
  }

  static func runToleratingNonZeroExit(_ args: [String], in dir: URL) throws -> (output: String, code: Int32, stderr: String) {
    throw SnapshotError.gitCommandFailed("git is only available on macOS")
  }
}

final class CatFileBatch {
  init(host: URL) throws {
    throw SnapshotError.gitCommandFailed("git is only available on macOS")
  }

  func read(_ id: String, kind: String) throws -> Data {
    throw SnapshotError.gitCommandFailed("git is only available on macOS")
  }

  func close() {}
}

#endif

/// Hashes the snapshot folder into blobs and trees, in memory. Each object goes to
/// `sink`; `status()` passes a no-op so nothing is written.
/// Matches paths against a `.gitignore` file, following git's documented semantics:
/// blank lines and `#` comments are ignored, `!` negates, trailing `/` matches directories only,
/// a pattern containing a slash (other than the trailing one) is anchored to the `.gitignore`'s
/// directory, `*` and `?` match within a component, `[...]` is a character class, and `**`
/// matches any number of components. Later patterns override earlier ones.
struct GitIgnoreMatcher {
  private struct Pattern {
    let negated: Bool
    let directoryOnly: Bool
    let anchored: Bool
    let regex: NSRegularExpression
  }

  private let patterns: [Pattern]

  init(content: String) {
    var patterns: [Pattern] = []
    for rawLine in content.split(separator: "\n", omittingEmptySubsequences: false) {
      var line = String(rawLine).trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      var negated = false
      if line.hasPrefix("!") { negated = true; line = String(line.dropFirst()) }
      var directoryOnly = false
      if line.hasSuffix("/") { directoryOnly = true; line = String(line.dropLast()) }
      // A leading slash just anchors the pattern; it is not part of the pattern.
      var anchored = line.contains("/")
      if line.hasPrefix("/") { line = String(line.dropFirst()); anchored = true }
      line = line.replacingOccurrences(of: "\\!", with: "!").replacingOccurrences(of: "\\#", with: "#")
      let regex = try! NSRegularExpression(
        pattern: "^" + Self.globToRegex(line) + "$", options: [])
      patterns.append(Pattern(negated: negated, directoryOnly: directoryOnly, anchored: anchored, regex: regex))
    }
    self.patterns = patterns
  }

  /// True when `path` (relative to the `.gitignore`'s directory) is ignored.
  func isIgnored(_ path: String) -> Bool {
    var result = false
    for pattern in patterns {
      if matches(pattern, path: path) { result = !pattern.negated }
    }
    return result
  }

  private func matches(_ pattern: Pattern, path: String) -> Bool {
    let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if pattern.directoryOnly {
      // Any parent directory matching the pattern means the file is inside it.
      let prefixes = (1..<components.count).map { components[0..<$0].joined(separator: "/") }
      return prefixes.contains { prefix in
        pattern.anchored ? matchesFull(pattern, path: prefix) : matchesBasename(pattern, path: prefix)
      }
    }
    if pattern.anchored {
      return matchesFull(pattern, path: path)
    }
    return matchesBasename(pattern, path: path)
  }

  private func matchesFull(_ pattern: Pattern, path: String) -> Bool {
    let range = NSRange(location: 0, length: (path as NSString).length)
    return pattern.regex.firstMatch(in: path, range: range) != nil
  }

  private func matchesBasename(_ pattern: Pattern, path: String) -> Bool {
    let basename = path.split(separator: "/").last.map(String.init) ?? path
    let range = NSRange(location: 0, length: (basename as NSString).length)
    return pattern.regex.firstMatch(in: basename, range: range) != nil
  }

  private static func globToRegex(_ glob: String) -> String {
    if glob == "**" { return ".*" }
    var result = glob
    if result.hasPrefix("**/") {
      result = "\u{1}" + String(result.dropFirst(3))
    } else if result.hasSuffix("/**") {
      result = String(result.dropLast(3)) + "\u{2}"
    } else if result.contains("/**/") {
      result = result.replacingOccurrences(of: "/**/", with: "/\u{3}")
    }
    var pattern = ""
    var index = result.startIndex
    while index < result.endIndex {
      let c = result[index]
      switch c {
      case "\u{1}": pattern += "(?:.*/)?"
      case "\u{2}": pattern += "/.*"
      case "\u{3}": pattern += "(?:.*/)?"
      case "*": pattern += "[^/]*"
      case "?": pattern += "[^/]"
      case "[":
        let start = index
        index = result.index(after: index)
        while index < result.endIndex && result[index] != "]" { index = result.index(after: index) }
        if index >= result.endIndex {
          // Unmatched "[" — treat it literally; leave index on the "[".
          pattern += "\\["
          index = start
        } else {
          var klass = String(result[start...index])
          if klass.hasPrefix("[!") { klass = "[^" + klass.dropFirst(2) }
          pattern += klass
          // Leave index on "]"; the loop's bottom line skips past it.
        }
      default:
        pattern += NSRegularExpression.escapedPattern(for: String(c))
      }
      index = result.index(after: index)
    }
    return pattern
  }
}

struct FolderScan {
  /// Receives each blob and tree: its ID, its kind and its content.
  /// Blob content is only passed when the object is not already stored.
  typealias Sink = (_ id: String, _ kind: String, _ content: Data) throws -> Void
  /// True if the object is already stored (unchanged files are not re-read).
  typealias Contains = (_ id: String) -> Bool

  /// Names never hashed, at any depth.
  static let excluded: Set<String> = [".snapshot", ".git", ".DS_Store"]

  let root: URL
  /// HEAD's files. A symlink already there is carried over without being read.
  let headFiles: [String: FileEntry]
  let contains: Contains
  let sink: Sink
  /// Regular files and symlinks found by the last `run()`, keyed by path from the root.
  private(set) var files: [String: FileEntry] = [:]

  init(root: URL, headFiles: [String: FileEntry], contains: @escaping Contains, sink: @escaping Sink) {
    self.root = root
    self.headFiles = headFiles
    self.contains = contains
    self.sink = sink
  }

  /// Scans the folder and returns the root tree ID.
  mutating func run() throws -> String {
    try scanDirectory(root, prefix: "").id
  }

  private mutating func scanDirectory(_ dir: URL, prefix: String) throws -> (id: String, count: Int) {
    let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    var entries: [TreeEntry] = []
    for name in names where !Self.excluded.contains(name) {
      let url = dir.appendingPathComponent(name)
      let path = prefix + name
      let attributes = try attributesOf(url, path)
      let type = attributes[.type] as? FileAttributeType
      if type == .typeDirectory {
        let sub = try scanDirectory(url, prefix: path + "/")
        if sub.count > 0 {
          entries.append(TreeEntry(mode: "40000", name: name, id: sub.id))
        }
      } else if type == .typeRegular {
        let (mode, id) = try hashFile(url, path, attributes)
        files[path] = FileEntry(mode: mode, id: id)
        entries.append(TreeEntry(mode: mode, name: name, id: id))
      } else if type == .typeSymbolicLink {
        guard let carried = headFiles[path], carried.mode == "120000" else {
          throw SnapshotError.unsupportedFileType(path)
        }
        files[path] = carried
        entries.append(TreeEntry(mode: "120000", name: name, id: carried.id))
      } else {
        throw SnapshotError.unsupportedFileType(path)
      }
    }
    let content = encodeTree(entries)
    let id = GitObject.id(kind: "tree", content: content)
    if !contains(id) {
      try sink(id, "tree", content)
    }
    return (id, entries.count)
  }

  private func hashFile(
    _ url: URL, _ path: String, _ attributes: [FileAttributeKey: Any]
  ) throws -> (mode: String, id: String) {
    let size = (attributes[.size] as? NSNumber)?.intValue ?? -1
    let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    let mode = (permissions & 0o111) != 0 ? "100755" : "100644"
    guard let handle = FileHandle(forReadingAtPath: url.path) else {
      throw SnapshotError.unreadableFile(path)
    }
    defer { try? handle.close() }
    // Hash in chunks; the declared size is checked against the bytes read.
    var hasher = Insecure.SHA1()
    hasher.update(data: Data("blob \(size)\0".utf8))
    var read = 0
    while true {
      let chunk = handle.readData(ofLength: 1 << 20)
      if chunk.isEmpty { break }
      hasher.update(data: chunk)
      read += chunk.count
    }
    guard read == size else { throw SnapshotError.fileChangedDuringRead(path) }
    let id = hexString(hasher.finalize())
    // Only write the object when it is missing; unchanged files are already stored.
    if !contains(id) {
      let content: Data
      do {
        content = try Data(contentsOf: url)
      } catch {
        throw SnapshotError.unreadableFile(path)
      }
      try sink(id, "blob", content)
    }
    return (mode, id)
  }

  private func attributesOf(_ url: URL, _ path: String) throws -> [FileAttributeKey: Any] {
    do {
      return try FileManager.default.attributesOfItem(atPath: url.path)
    } catch {
      throw SnapshotError.unreadableFile(path)
    }
  }
}

/// Kind of change reported by `status()`.
public enum ChangeKind: String, Equatable, Sendable {
  case added, modified, removed
}

/// One changed path, as reported by `status()`.
public struct Change: Equatable, Sendable {
  public let path: String
  public let kind: ChangeKind
}

/// One commit in the snapshot's history, as reported by `log()` and `history(of:)`.
public struct CommitInfo: Equatable, Sendable {
  public let id: String
  public let message: String
  public let author: String
  public let date: Date
}

/// The outcome of a merge-back run.
public struct MergeBackReport: Equatable, Sendable {
  public enum Outcome: String, Equatable, Sendable {
    /// The merge completed and was committed as "Snapshot merged".
    case merged
    /// A precheck or conflict refusal; the HGR was not changed and the run committed nothing.
    case refused
  }

  public let outcome: Outcome
  /// The files the merge wrote or deleted in the HGR.
  public let mergedFiles: [String]
  /// The files the merge refused to merge (precheck or conflict).
  public let refusedFiles: [String]
  /// The `.snapshot/merge_fail.md` path, present on refusal.
  public let mergeFailPath: URL?

  public init(outcome: Outcome, mergedFiles: [String], refusedFiles: [String], mergeFailPath: URL?) {
    self.outcome = outcome
    self.mergedFiles = mergedFiles
    self.refusedFiles = refusedFiles
    self.mergeFailPath = mergeFailPath
  }
}

/// Contents of `.snapshot/base.json`: the host path, base commit ID, author and branch.
struct SnapshotState: Codable {
  let host: String
  let base: String
  let author: String
  let branch: String
}

extension CommitRecord {
  /// The public view of this commit.
  var info: CommitInfo {
    CommitInfo(id: id, message: message, author: author, date: date)
  }
}

/// The snapshot folder (SR) for one clean host git repository (HGR), one user,
/// one device. See `doc/07XegA-Snapshot-for-Git.md`.
///
/// The constructor only stores the parameters; all I/O happens in `initialize(host:)`
/// and later methods. The author and the branch are read from the HGR at `initialize(host:)`
/// and recorded in `base.json`. The host is only needed for `initialize(host:)` and
/// merge-back()/sync(); the other commands never read it.
public final class Snapshot {
  /// The snapshot folder (SR). Must not overlap the host: neither path is
  /// inside the other.
  public let root: URL
  /// Source of commit time; tests inject a fixed value.
  public let clock: () -> Date

  /// - Parameters:
  ///   - root: snapshot folder (SR); must not overlap the host.
  ///   - clock: source of commit time; tests inject a fixed value.
  public init(
    root: URL,
    clock: @escaping () -> Date = Date.init
  ) {
    self.root = root
    self.clock = clock
  }

  /// Creates `.snapshot/` in `root` from the host's HEAD commit: reads the HGR's
  /// identity and branch, copies its objects, checks out its files with their modes,
  /// and writes `HEAD` and `base.json` (host path, base commit ID, author and branch).
  /// Idempotent: does nothing if `.snapshot/` exists. On failure, leaves `root` as it was.
  /// - Parameter host: clean host git repository (HGR); read-only.
  /// - Throws: `rootOverlapsHost`, `rootNotEmpty`, `hostNotRepository`, `hostNotClean`,
  ///   `hostNotOnBranch`, `hostNotConfigured`, `gitCommandFailed`.
  public func initialize(host: URL) throws {
    let fm = FileManager.default
    guard !fm.fileExists(atPath: snapshotDir.path) else { return }
    try checkPlacement(host: host)
    try checkHost(host: host)
    let identity = try readIdentity(host: host)
    let rootExisted = fm.fileExists(atPath: root.path)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    do {
      try copyHead(host: host, author: identity.author, branch: identity.branch)
    } catch {
      discardPartialInit(removeRoot: !rootExisted)
      throw error
    }
  }

  /// Records the folder as a commit on top of `HEAD` and moves `HEAD` to it.
  /// - Returns: the new commit ID.
  /// - Throws: `notInitialized`, `nothingToCommit`, `unsupportedFileType`,
  ///   `fileChangedDuringRead`, `unreadableFile`, `corruptObject`.
  public func commit(_ message: String) throws -> String {
    guard !FileManager.default.fileExists(atPath: mergeLockURL.path) else {
      throw SnapshotError.mergeInProgress
    }
    let (head, state) = try readState()
    let headTree = try store.readCommit(head).tree
    let writer = store
    var scan = FolderScan(
      root: root,
      headFiles: try store.flatten(tree: headTree),
      contains: { id in writer.exists(id) },
      sink: { id, kind, content in
        try writer.writeIfMissing(id: id, kind: kind, content: content)
      })
    let treeID = try scan.run()
    guard treeID != headTree else { throw SnapshotError.nothingToCommit }
    let seconds = Int(clock().timeIntervalSince1970)
    let content = encodeCommit(
      tree: treeID, parent: head, author: state.author, seconds: seconds, message: message)
    let id = GitObject.id(kind: "commit", content: content)
    try store.writeIfMissing(id: id, kind: "commit", content: content)
    try writeHead(id)
    return id
  }

  /// Compares the folder with `HEAD`. Hashes the folder in memory; writes nothing.
  /// - Returns: added, modified and removed paths, sorted by path.
  /// - Throws: `notInitialized`, `unreadableFile`, `unsupportedFileType`.
  public func status() throws -> [Change] {
    let (head, _) = try readState()
    let headFiles = try store.flatten(tree: store.readCommit(head).tree)
    var scan = FolderScan(root: root, headFiles: headFiles, contains: { _ in true }, sink: { _, _, _ in })
    _ = try scan.run()
    return Self.changes(from: headFiles, to: scan.files)
  }

  /// Commits from `HEAD` back to the base commit, newest first.
  /// - Throws: `notInitialized`, `corruptSnapshot`.
  public func log() throws -> [CommitInfo] {
    let (head, state) = try readState()
    return try chain(from: head, base: state.base).map(\.info)
  }

  /// Commits where `path` changed (added, modified or removed), newest first.
  /// The base commit is never reported.
  /// - Throws: `notInitialized`, `corruptSnapshot`.
  public func history(of path: String) throws -> [CommitInfo] {
    let (head, state) = try readState()
    var result: [CommitInfo] = []
    let commits = try chain(from: head, base: state.base)
    for record in commits where record.id != state.base {
      guard let parentID = record.parent else { continue }
      let parent = try store.readCommit(parentID)
      let now = try store.lookup(path, tree: record.tree)
      let before = try store.lookup(path, tree: parent.tree)
      if now != before {
        result.append(record.info)
      }
    }
    return result
  }

  /// Three-way merge of the SR's changes into the HGR, per file, then committed as
  /// "Snapshot merged". A failure rolls the HGR back and leaves the SR unchanged except
  /// for marker-filled files copied on conflict; the HGR is never left dirty.
  /// - Throws: `notInitialized`, `snapshotNotClean`, `mergeInProgress`, `identityMismatch`,
  ///   `branchMismatch`, `hostNotRepository`, `hostNotClean`, `hostNotOnBranch`,
  ///   `hostNotConfigured`, `unsupportedFileType`, `unreadableFile`, `corruptSnapshot`,
  ///   `gitCommandFailed`, `outsideEdit`.
  /// - Returns: `.merged` on success; `.refused` for a precheck or conflict refusal.
  public func mergeBack() throws -> MergeBackReport {
    let (head, state) = try readState()
    let hostRootURL = URL(fileURLWithPath: state.host)
    guard !FileManager.default.fileExists(atPath: mergeLockURL.path) else {
      throw SnapshotError.mergeInProgress
    }
    FileManager.default.createFile(atPath: mergeLockURL.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: mergeLockURL) }

    let headRecord = try store.readCommit(head)
    let baseRecord = try store.readCommit(state.base)

    // Clean check: the SR must be clean and the HGR must be clean, with the recorded identity.
    let srChanges = try status()
    guard srChanges.isEmpty else { throw SnapshotError.snapshotNotClean }
    try checkHost(host: hostRootURL)
    let identity = try readIdentity(host: hostRootURL)
    guard identity.author == state.author else { throw SnapshotError.identityMismatch }
    guard identity.branch == state.branch else { throw SnapshotError.branchMismatch }

    // The base and HEAD trees, and the HGR's current tree.
    let baseFiles = try store.flatten(tree: baseRecord.tree)
    let headFiles = try store.flatten(tree: headRecord.tree)
    let changes = Self.changes(from: baseFiles, to: headFiles)

    let batch = try CatFileBatch(host: hostRootURL)
    defer { batch.close() }
    let hostHeadID = try Git.run(["rev-parse", "--verify", "HEAD^{commit}"], in: hostRootURL)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard isObjectID(hostHeadID) else {
      throw SnapshotError.gitCommandFailed("host has no commit")
    }
    let hostHead = try parseCommit(id: hostHeadID, content: try batch.read(hostHeadID, kind: "commit"))
    let hostFiles = try flattenHostTree(hostHead.tree, batch: batch)

    // The .gitignore matcher, built from the SR's own .gitignore (never the HGR's).
    let gitIgnore = GitIgnoreMatcher(content: (try? String(
      contentsOf: root.appendingPathComponent(".gitignore"), encoding: .utf8)) ?? "")

    // Classify the SR's changes against the base.
    struct MergeAction {
      enum Kind: Equatable { case delete, copy, merge }
      let path: String
      let kind: Kind
      let base: FileEntry?
      let host: FileEntry?
      let sr: FileEntry?
    }
    var actions: [MergeAction] = []
    var refusals: [(path: String, reason: String)] = []

    for change in changes {
      let path = change.path
      let base = baseFiles[path]
      let sr = headFiles[path]
      let host = hostFiles[path]
      // Symlinks are ignored at merge-back.
      if (base?.mode == "120000") || (sr?.mode == "120000") || (host?.mode == "120000") { continue }
      if sr == nil {
        // The SR deleted the file.
        guard host != nil else { continue }  // both sides deleted: nothing to do
        guard host?.id == base?.id else {
          refusals.append((path, "file changed on one side but deleted on the other"))
          continue
        }
        actions.append(MergeAction(path: path, kind: .delete, base: base, host: host, sr: nil))
        continue
      }
      // The SR added or modified the file.
      if host == nil {
        // The HGR never had it: the SR's version is copied verbatim.
        guard base == nil else {
          refusals.append((path, "file changed on one side but deleted on the other"))
          continue
        }
        actions.append(MergeAction(path: path, kind: .copy, base: nil, host: nil, sr: sr))
        continue
      }
      if host == base {
        actions.append(MergeAction(path: path, kind: .copy, base: base, host: host, sr: sr))
        continue
      }
      if base == nil && host?.id == sr?.id {
        // Added on both sides with identical content: copying is trivial.
        actions.append(MergeAction(path: path, kind: .copy, base: nil, host: host, sr: sr))
        continue
      }
      actions.append(MergeAction(path: path, kind: .merge, base: base, host: host, sr: sr))
    }

    // Precheck.
    var kept: [MergeAction] = []
    for action in actions {
      var reason: String?
      let srURL = root.appendingPathComponent(action.path)
      let hostURL = hostRootURL.appendingPathComponent(action.path)
      // .gitignore refusal; the .gitignore file itself is exempt.
      if action.path != ".gitignore", gitIgnore.isIgnored(action.path) {
        reason = "file matches .gitignore — rename it so it no longer matches, or remove it from the SR"
      }
      if reason == nil, action.kind != .delete, action.host != action.base {
        // Both sides changed: binary or mode conflicts are refused.
        let hostBinary = Self.isBinary(try Data(contentsOf: hostURL))
        let srBinary = Self.isBinary(try Data(contentsOf: srURL))
        if hostBinary || srBinary {
          reason = "binary file changed on both sides — rename or remove it from the SR"
        }
        if reason == nil {
          let hostMode = action.host?.mode ?? "100644"
          let srMode = action.sr?.mode ?? "100644"
          let baseMode = action.base?.mode
          if hostMode != baseMode && hostMode != srMode {
            reason = "mode conflict — fix the mode on one side"
          }
        }
        if reason == nil, action.base == nil && action.host?.id != action.sr?.id {
          reason = "file added on both sides with different content — resolve by hand in the SR"
        }
      }
      if let reason {
        refusals.append((action.path, reason))
      } else {
        kept.append(action)
      }
    }

    if !refusals.isEmpty {
      let path = try writeMergeFail(refusals)
      return MergeBackReport(outcome: .refused, mergedFiles: [], refusedFiles: refusals.map(\.path), mergeFailPath: path)
    }

    // Merge in place.
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
      "snapshot-merge-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    var writtenPaths: [String] = []
    var deletedPaths: [String] = []
    var conflicting: [(path: String, url: URL)] = []
    // Every path the run began modifying, recorded before the write so a
    // mid-write failure is still rolled back.
    var attemptedPaths: [String] = []
    var committed = false

    do {
      for (index, action) in kept.enumerated() {
        let hostURL = hostRootURL.appendingPathComponent(action.path)
        let srURL = root.appendingPathComponent(action.path)
        switch action.kind {
        case .delete:
          attemptedPaths.append(action.path)
          try FileManager.default.removeItem(at: hostURL)
          deletedPaths.append(action.path)
        case .copy:
          attemptedPaths.append(action.path)
          let content = try Data(contentsOf: srURL)
          try FileManager.default.createDirectory(
            at: hostURL.deletingLastPathComponent(), withIntermediateDirectories: true)
          try content.write(to: hostURL)
          try setMode(action.sr?.mode ?? "100644", on: hostURL)
          writtenPaths.append(action.path)
        case .merge:
          attemptedPaths.append(action.path)
          let baseContent: Data
          if let base = action.base {
            baseContent = try store.read(base.id, kind: "blob")
          } else {
            baseContent = Data()
          }
          let baseURL = tempDir.appendingPathComponent("base-\(index).tmp")
          try baseContent.write(to: baseURL)
          let (_, mergeCode, mergeStderr) = try Git.runToleratingNonZeroExit(
            ["merge-file", "--", hostURL.path, baseURL.path, srURL.path], in: hostRootURL)
          guard mergeCode == 0 || (mergeCode >= 1 && mergeCode <= 127) else {
            throw SnapshotError.gitCommandFailed(
              mergeStderr.isEmpty ? "git merge-file failed (exit \(mergeCode))" : mergeStderr)
          }
          let merged = try Data(contentsOf: hostURL)
          if mergeCode > 0 || Self.hasConflictMarkers(merged) {
            conflicting.append((action.path, hostURL))
            continue
          }
          try setMode(action.sr?.mode ?? "100644", on: hostURL)
          writtenPaths.append(action.path)
        }
      }

      if !conflicting.isEmpty {
        // Copy the marker-filled files into the SR, roll back the HGR, refuse.
        for (path, hostFileURL) in conflicting {
          let srURL = root.appendingPathComponent(path)
          if FileManager.default.fileExists(atPath: srURL.path) {
            try FileManager.default.removeItem(at: srURL)
          }
          try FileManager.default.copyItem(at: hostFileURL, to: srURL)
        }
        try rollback(
          hostURL: hostRootURL,
          paths: attemptedPaths,
          tracked: Set(hostFiles.keys))
        let refusalList = conflicting.map { ($0.path, "conflict — resolve the markers in the SR") }
        let path = try writeMergeFail(refusalList)
        return MergeBackReport(
          outcome: .refused,
          mergedFiles: [],
          refusedFiles: refusalList.map(\.0),
          mergeFailPath: path)
      }

      // Outside-edit check: the HGR's uncommitted changes must be exactly what we wrote.
      let status = try Git.run(["status", "--porcelain=v1", "-z", "--untracked-files=all"], in: hostRootURL)
      let actual = Self.changedPaths(from: status)
      let intended = Set(writtenPaths + deletedPaths)
      let unexpected = actual.subtracting(intended).sorted()
      if !unexpected.isEmpty {
        // A change we did not make means something else edited the HGR during the merge.
        throw SnapshotError.outsideEdit(unexpected.first ?? "unknown")
      }

      // Commit. Skipped when nothing is staged (e.g. identical changes on both
      // sides) so the refresh still moves the base to the HGR's HEAD.
      for path in writtenPaths {
        _ = try Git.run(["add", "--", path], in: hostRootURL)
      }
      for path in deletedPaths {
        _ = try Git.run(["rm", "--", path], in: hostRootURL)
      }
      let staged = try Git.run(["diff", "--cached", "--name-only"], in: hostRootURL)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if !staged.isEmpty {
        _ = try Git.run(["commit", "-q", "-m", "Snapshot merged"], in: hostRootURL)
        committed = true
      }

      // SR refresh.
      let newCommitID = try Git.run(["rev-parse", "HEAD"], in: hostRootURL)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let commitContent = try batch.read(newCommitID, kind: "commit")
      let newRecord = try parseCommit(id: newCommitID, content: commitContent)
      try store.writeIfMissing(id: newCommitID, kind: "commit", content: commitContent)
      try copyObjects(tree: newRecord.tree, batch: batch)
      try updateFiles(from: newRecord.tree, batch: batch)
      try writeHead(newCommitID)
      try JSONEncoder().encode(SnapshotState(
        host: state.host,
        base: newCommitID,
        author: state.author,
        branch: state.branch))
        .write(to: baseURL, options: .atomic)
    } catch {
      let original = error
      // A failure before or at the commit leaves the HGR dirty or partly staged:
      // roll it back. If the commit succeeded, the HGR is ahead of the SR — leave
      // the commit (a rerun self-heals) rather than destroy it.
      if !committed {
        do {
          try rollback(
            hostURL: hostRootURL,
            paths: attemptedPaths,
            tracked: Set(hostFiles.keys))
        } catch {
          // A failed rollback must not hide the error that caused it: name the
          // paths left dirty and carry the original error's description.
          let failedPaths: [String]
          if case .rollbackFailed(let paths, _) = error as? SnapshotError {
            failedPaths = paths
          } else {
            failedPaths = attemptedPaths
          }
          throw SnapshotError.rollbackFailed(paths: failedPaths, cause: "\(original)")
        }
      }
      throw original
    }

    // A passing run deletes the failure report.
    try? FileManager.default.removeItem(at: mergeFailURL)

    return MergeBackReport(
      outcome: .merged,
      mergedFiles: writtenPaths + deletedPaths,
      refusedFiles: [],
      mergeFailPath: nil)
  }

  /// Makes the two sides aligned: merges the SR's changes back into the HGR (if
  /// any are unmerged), then materializes the HGR's state into the SR. The SR
  /// must have no uncommitted changes. A refusal returns the refused
  /// `MergeBackReport`; it never throws.
  ///
  /// - Throws: `notInitialized`, `snapshotNotClean`, `mergeInProgress`,
  ///   `identityMismatch`, `branchMismatch`, `outsideEdit`, `unsupportedFileType`.
  ///   git subprocess failures: see section 7.
  public func sync() throws -> MergeBackReport {
    return try mergeBack()
  }

  // MARK: - Private

  private var snapshotDir: URL { root.appendingPathComponent(".snapshot") }
  private var objectsDir: URL { snapshotDir.appendingPathComponent("objects") }
  private var headURL: URL { snapshotDir.appendingPathComponent("HEAD") }
  private var baseURL: URL { snapshotDir.appendingPathComponent("base.json") }
  private var mergeLockURL: URL { snapshotDir.appendingPathComponent("merge.lock") }
  private var mergeFailURL: URL { snapshotDir.appendingPathComponent("merge_fail.md") }
  private var store: ObjectStore { ObjectStore(directory: objectsDir) }

  /// Commits from `head` back to `base`, stopping at `base` without following its parent.
  private func chain(from head: String, base: String) throws -> [CommitRecord] {
    var records: [CommitRecord] = []
    var next: String? = head
    while let id = next {
      let record = try store.readCommit(id)
      records.append(record)
      next = id == base ? nil : record.parent
    }
    return records
  }

  /// Reads `HEAD` and `base.json`, and checks that both commits are stored.
  private func readState() throws -> (head: String, state: SnapshotState) {
    guard FileManager.default.fileExists(atPath: snapshotDir.path) else {
      throw SnapshotError.notInitialized
    }
    guard let headText = try? String(contentsOf: headURL, encoding: .utf8),
          let baseData = try? Data(contentsOf: baseURL),
          let state = try? JSONDecoder().decode(SnapshotState.self, from: baseData)
    else { throw SnapshotError.corruptSnapshot }
    let head = headText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isObjectID(head), isObjectID(state.base),
          !state.author.isEmpty, !state.branch.isEmpty,
          store.exists(head), store.exists(state.base)
    else { throw SnapshotError.corruptSnapshot }
    return (head, state)
  }

  private func writeHead(_ id: String) throws {
    try Data("\(id)\n".utf8).write(to: headURL, options: .atomic)
  }

  /// Checks that `root` does not overlap `host` and is absent or empty.
  private func checkPlacement(host: URL) throws {
    let rootPath = Self.slashed(root)
    let hostPath = Self.slashed(host)
    if rootPath.hasPrefix(hostPath) || hostPath.hasPrefix(rootPath) {
      throw SnapshotError.rootOverlapsHost
    }
    if FileManager.default.fileExists(atPath: root.path) {
      let items = try? FileManager.default.contentsOfDirectory(atPath: root.path)
      guard let items, items.isEmpty else { throw SnapshotError.rootNotEmpty }
    }
  }

  /// Checks that `host` is a git repository's top level with no changes or operation in progress.
  private func checkHost(host: URL) throws {
    let top = (try? Git.run(["rev-parse", "--show-toplevel"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let top, Self.slashed(URL(fileURLWithPath: top)) == Self.slashed(host) else {
      throw SnapshotError.hostNotRepository
    }
    let dirty = try Git.run(["status", "--porcelain=v1", "--untracked-files=all"], in: host)
    guard dirty.isEmpty else { throw SnapshotError.hostNotClean }
    for marker in Self.operationMarkers {
      let path = try Git.run(["rev-parse", "--git-path", marker], in: host)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if FileManager.default.fileExists(atPath: URL(fileURLWithPath: path, relativeTo: host).path) {
        throw SnapshotError.hostNotClean
      }
    }
  }

  /// Reads the HGR's identity (`git config user.name`/`user.email`, in the form
  /// `Name <email>`) and its branch (`git symbolic-ref --short HEAD`).
  private func readIdentity(host: URL) throws -> (author: String, branch: String) {
    let branch = (try? Git.run(["symbolic-ref", "--short", "HEAD"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let branch, !branch.isEmpty else { throw SnapshotError.hostNotOnBranch }
    let name = (try? Git.run(["config", "user.name"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let email = (try? Git.run(["config", "user.email"], in: host))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let name, !name.isEmpty, let email, !email.isEmpty else {
      throw SnapshotError.hostNotConfigured
    }
    return (author: "\(name) <\(email)>", branch: branch)
  }

  /// Git's per-operation state files and directories in the git directory.
  private static let operationMarkers = [
    "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG",
    "REBASE_HEAD", "rebase-merge", "rebase-apply",
  ]

  /// Copies the host's HEAD commit, its trees and blobs into the SR, and writes `HEAD` and `base.json`.
  private func copyHead(host: URL, author: String, branch: String) throws {
    try FileManager.default.createDirectory(at: objectsDir, withIntermediateDirectories: true)
    let head = try Git.run(["rev-parse", "--verify", "HEAD^{commit}"], in: host)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard isObjectID(head) else { throw SnapshotError.gitCommandFailed("host has no commit") }
    let batch = try CatFileBatch(host: host)
    defer { batch.close() }
    let commitContent = try batch.read(head, kind: "commit")
    try store.writeIfMissing(id: head, kind: "commit", content: commitContent)
    let tree = try parseCommit(id: head, content: commitContent).tree
    try copyTree(tree, into: root, batch: batch)
    try writeHead(head)
    try JSONEncoder().encode(SnapshotState(host: host.path, base: head, author: author, branch: branch))
      .write(to: baseURL, options: .atomic)
  }

  /// Copies one tree into the SR's store and checks its files out into `dir`.
  private func copyTree(_ id: String, into dir: URL, batch: CatFileBatch) throws {
    let content = try batch.read(id, kind: "tree")
    try store.writeIfMissing(id: id, kind: "tree", content: content)
    for entry in try parseTree(content) {
      let url = dir.appendingPathComponent(entry.name)
      if entry.isTree {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        try copyTree(entry.id, into: url, batch: batch)
      } else {
        let blob = try batch.read(entry.id, kind: "blob")
        try store.writeIfMissing(id: entry.id, kind: "blob", content: blob)
        try checkout(blob, mode: entry.mode, to: url)
      }
    }
  }

  private func checkout(_ content: Data, mode: String, to url: URL) throws {
    if mode == "120000" {
      try? FileManager.default.removeItem(at: url)
      try FileManager.default.createSymbolicLink(
        atPath: url.path, withDestinationPath: String(decoding: content, as: UTF8.self))
      return
    }
    try content.write(to: url)
    try FileManager.default.setAttributes(
      [.posixPermissions: mode == "100755" ? 0o755 : 0o644], ofItemAtPath: url.path)
  }

  // MARK: - merge-back helpers

  /// Flattens the HGR's tree via the batch reader, keyed by path from the tree's root.
  private func flattenHostTree(_ tree: String, batch: CatFileBatch, prefix: String = "") throws -> [String: FileEntry] {
    var files: [String: FileEntry] = [:]
    let content = try batch.read(tree, kind: "tree")
    for entry in try parseTree(content) {
      let path = prefix + entry.name
      if entry.isTree {
        files.merge(try flattenHostTree(entry.id, batch: batch, prefix: path + "/")) { _, new in new }
      } else {
        files[path] = FileEntry(mode: entry.mode, id: entry.id)
      }
    }
    return files
  }

  /// True for binary content: a NUL byte in the first 8000 bytes (git's own heuristic).
  static func isBinary(_ data: Data) -> Bool {
    let limit = min(data.count, 8000)
    for i in 0..<limit {
      if data[i] == 0 { return true }
    }
    return false
  }

  /// True when the merged content contains conflict markers.
  static func hasConflictMarkers(_ data: Data) -> Bool {
    String(decoding: data, as: UTF8.self).contains("<<<<<<<")
  }

  /// The changed paths in `git status --porcelain=v1 -z --untracked-files=all` output.
  /// With `-z`, entries are NUL-terminated and paths are unquoted, so non-ASCII names
  /// match the paths the merge wrote.
  static func changedPaths(from status: String) -> Set<String> {
    var paths = Set<String>()
    for entry in status.split(separator: "\0", omittingEmptySubsequences: true) {
      guard entry.count >= 3 else { continue }
      paths.insert(String(entry.dropFirst(3)))
    }
    return paths
  }

  /// Sets the executable bit from the git mode (`100755` → `755`, anything else → `644`).
  private func setMode(_ mode: String, on url: URL) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: mode == "100755" ? 0o755 : 0o644], ofItemAtPath: url.path)
  }

  /// Rolls the HGR back to its pre-run state: tracked paths are restored from HEAD,
  /// paths the run created that HEAD does not track are deleted.
  private func rollback(hostURL: URL, paths: [String], tracked: Set<String>) throws {
    var failed: [String] = []
    for path in paths {
      let fileURL = hostURL.appendingPathComponent(path)
      if tracked.contains(path) {
        do {
          _ = try Git.run(["restore", "--staged", "--worktree", "--", path], in: hostURL)
        } catch {
          failed.append(path)
        }
      } else {
        do {
          // A path the run never actually created (e.g. the write failed before
          // the file appeared) is not a rollback failure.
          if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
          }
        } catch {
          failed.append(path)
        }
      }
    }
    if !failed.isEmpty { throw SnapshotError.rollbackFailed(paths: failed, cause: nil) }
  }

  /// Writes `.snapshot/merge_fail.md` and returns its path.
  private func writeMergeFail(_ refusals: [(path: String, reason: String)]) throws -> URL {
    var text = "# Merge-back refused\n\n"
    for (path, reason) in refusals {
      text += "- \(path): \(reason)\n"
    }
    try Data(text.utf8).write(to: mergeFailURL, options: .atomic)
    return mergeFailURL
  }

  /// Copies the new commit's trees and blobs into the SR's objects.
  private func copyObjects(tree: String, batch: CatFileBatch) throws {
    let content = try batch.read(tree, kind: "tree")
    try store.writeIfMissing(id: tree, kind: "tree", content: content)
    for entry in try parseTree(content) {
      if entry.isTree {
        try copyObjects(tree: entry.id, batch: batch)
      } else {
        let blob = try batch.read(entry.id, kind: "blob")
        try store.writeIfMissing(id: entry.id, kind: "blob", content: blob)
      }
    }
  }

  /// Makes the SR's files match the new tree: deletes files not in the tree and
  /// writes each file in the tree.
  /// Makes the SR's files match the new tree: deletes files not in the tree and
  /// writes each file in the tree. On failure, restores the pre-refresh state of
  /// every file the run touched, then rethrows.
  private func updateFiles(from tree: String, batch: CatFileBatch) throws {
    let newFiles = try flattenHostTree(tree, batch: batch)
    let newPaths = Set(newFiles.keys)
    let fm = FileManager.default
    guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
    let rootPath = Self.resolvedRootPath(root)

    struct Backup {
      var content: Data  // regular file bytes, or the symlink target
      var mode: String   // "100755", "100644" or "120000"
    }
    var toDelete: [URL] = []
    var backups: [String: Backup] = [:]
    for case let url as URL in enumerator {
      let rel = String(url.path.dropFirst(rootPath.count + 1))
      if rel.split(separator: "/").contains(where: { FolderScan.excluded.contains(String($0)) }) { continue }
      let attrs = try fm.attributesOfItem(atPath: url.path)
      if (attrs[.type] as? FileAttributeType) == .typeDirectory { continue }
      let isSymlink = (attrs[.type] as? FileAttributeType) == .typeSymbolicLink
      let content: Data
      let mode: String
      if isSymlink {
        content = Data(try fm.destinationOfSymbolicLink(atPath: url.path).utf8)
        mode = "120000"
      } else {
        content = try Data(contentsOf: url)
        mode = ((attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0) & 0o111 != 0 ? "100755" : "100644"
      }
      backups[rel] = Backup(content: content, mode: mode)
      if !newPaths.contains(rel) { toDelete.append(url) }
    }

    do {
      for url in toDelete { try fm.removeItem(at: url) }
      for (path, entry) in newFiles {
        let url = root.appendingPathComponent(path)
        let content = try batch.read(entry.id, kind: "blob")
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try checkout(content, mode: entry.mode, to: url)
      }
    } catch {
      // The run changed the SR partway; restore the pre-refresh state of every
      // file it touched, then rethrow the original error.
      var restoreFailed: [String] = []
      for (rel, backup) in backups {
        let url = root.appendingPathComponent(rel)
        do {
          try checkout(backup.content, mode: backup.mode, to: url)
        } catch {
          restoreFailed.append(rel)
        }
      }
      if !restoreFailed.isEmpty {
        throw SnapshotError.rollbackFailed(paths: restoreFailed, cause: "\(error)")
      }
      throw error
    }
  }

  /// Removes what a failed `initialize(host:)` left in `root`. `root` was absent or empty before.
  private func discardPartialInit(removeRoot: Bool) {
    let fm = FileManager.default
    if removeRoot {
      try? fm.removeItem(at: root)
      return
    }
    for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] {
      try? fm.removeItem(at: root.appendingPathComponent(name))
    }
  }

  /// Changes from `old` to `new`, sorted by path.
  static func changes(from old: [String: FileEntry], to new: [String: FileEntry]) -> [Change] {
    var changes: [Change] = []
    for (path, entry) in new {
      if let previous = old[path] {
        if previous != entry { changes.append(Change(path: path, kind: .modified)) }
      } else {
        changes.append(Change(path: path, kind: .added))
      }
    }
    for path in old.keys where new[path] == nil {
      changes.append(Change(path: path, kind: .removed))
    }
    return changes.sorted { $0.path < $1.path }
  }

  /// Resolves `url` the way `FileManager.enumerator(at:)` does, so its prefix can be stripped from
  /// each yielded path. `URL.resolvingSymlinksInPath()` is a no-op on some systems, so `realpath` is used.
  private static func resolvedRootPath(_ root: URL) -> String {
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard let resolved = realpath(root.path, &buffer) else { return root.path }
    return String(cString: resolved)
  }

  /// A directory path with symlinks resolved and a trailing slash, for prefix tests.
  private static func slashed(_ url: URL) -> String {
    url.standardizedFileURL.resolvingSymlinksInPath().path + "/"
  }
}
