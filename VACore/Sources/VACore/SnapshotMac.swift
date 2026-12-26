import Foundation

#if os(macOS)
import Darwin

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
    let command = "git -C \(dir.path) \(args.joined(separator: " "))"
    throw SnapshotError.gitCommandFailed(
      "git is only available on macOS: \(command)")
  }

  static func runToleratingNonZeroExit(_ args: [String], in dir: URL) throws -> (output: String, code: Int32, stderr: String) {
    let command = "git -C \(dir.path) \(args.joined(separator: " "))"
    throw SnapshotError.gitCommandFailed(
      "git is only available on macOS: \(command)")
  }
}

final class CatFileBatch {
  init(host: URL) throws {
    throw SnapshotError.gitCommandFailed(
      "git is only available on macOS: cat-file --batch (host: \(host.path))")
  }

  func read(_ id: String, kind: String) throws -> Data {
    throw SnapshotError.gitCommandFailed(
      "git is only available on macOS: cat-file \(id) (\(kind))")
  }

  func close() {}
}

#endif
