import ArgumentParser
import Foundation
import VACore

/// `zid zuid`: prints a new ZUID for the current time. With `--time`, it prints
/// the start time and resolution of the window that a ZUID time prefix covers.
/// Mirrors `nf zuid` in nx-nameforma.
struct ZuidCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "zuid",
    abstract: "Print a new ZUID for the current time."
  )

  /// Characters of the OPB63_64 alphabet, which a ZUID text uses.
  private static let alphabet = Set(
    "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz"
  )

  /// Length of a ZUID time block.
  private static let timeBlockLength = 11

  @Argument(help: "ZUID text prefix (with --time).")
  var words: [String] = []

  @Flag(
    name: [.short, .long],
    help: "Interpret PREFIX as a ZUID time prefix and print its start time and resolution."
  )
  var time = false

  func run() throws {
    guard time else {
      guard words.isEmpty else {
        throw ValidationError("Prefix arguments require --time")
      }
      print(ZUID.create().text)
      return
    }
    guard words.count == 1 else {
      throw ValidationError("Single ZUID prefix expected")
    }
    try ZuidCommand.timeReport(for: words[0]).forEach { print($0) }
  }

  /// Start time (ISO 8601, UTC, milliseconds) and resolution in seconds of the
  /// window a ZUID text prefix covers. Like `nf zuid --time`, it reads the
  /// leading run of alphabet characters and uses only its first 11.
  /// - Parameter text: A ZUID text, or a prefix of one.
  /// - Returns: Two lines: the start time, then the resolution.
  /// - Throws: `ValidationError` if the time block is not a valid prefix.
  static func timeReport(for text: String) throws -> [String] {
    let block = String(
      text.prefix { alphabet.contains($0) }.prefix(timeBlockLength)
    )
    do {
      let (start, end) = try ZUID.timeRangeOf(block)
      let date = Date(timeIntervalSince1970: Double(start) / 1000)
      let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
      let seconds = String(format: "%.3f", Double(end - start) / 1000)
      return [iso, "resolution: \(seconds)s"]
    } catch {
      throw ValidationError("\(error)")
    }
  }
}
