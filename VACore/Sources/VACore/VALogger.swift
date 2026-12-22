import Foundation
import os

/// Logs through `os.Logger` with a `[VA<elapsed>-<zid>]` tag on every message,
/// such as `[VA0.123-07XD8x1Ab] summary arrived`.
/// `elapsed` is the seconds since a reference instant, which the first log call
/// sets, or which `resetElapsed(now:)` sets. `zid` is the first 9 characters of a
/// new ZUID for each log call.
/// The tag and the message are both `privacy: .public`, so they appear readable
/// in Console. Values interpolated into the message are public too. Use `log`
/// for the shared instance.
public struct VALogger: Sendable {
  /// Shared instance for the app.
  public static let log = VALogger(subsystem: "net.sc-voice.VA", category: "VA")

  /// Reference instant for elapsed times, or nil until the first log call.
  private static let elapsedReference = OSAllocatedUnfairLock<Date?>(initialState: nil)

  /// Sets the reference instant for the elapsed seconds in each log tag.
  /// Without a call to this, the first log call sets the reference.
  /// - Parameter now: the new reference instant, default the current time.
  public static func resetElapsed(now: Date = Date()) {
    elapsedReference.withLock { $0 = now }
  }

  /// Seconds from the reference instant to `time`, shown with 3 decimals. Sets
  /// the reference to `time` when none is set yet. Negative spans are zero.
  /// - Parameter time: the instant the log call was made.
  static func elapsedText(at time: Date) -> String {
    let reference = elapsedReference.withLock { ref -> Date in
      let r = ref ?? time
      ref = r
      return r
    }
    return String(format: "%.3f", max(0, time.timeIntervalSince(reference)))
  }

  /// The wrapped `os.Logger`.
  let logger: Logger

  /// Creates a logger for a subsystem and category.
  /// - Parameters:
  ///   - subsystem: `os` subsystem, usually the bundle id.
  ///   - category: `os` category, such as `llm`.
  public init(subsystem: String, category: String) {
    logger = Logger(subsystem: subsystem, category: category)
  }

  /// The one place a message is built and written: the tag, then the message.
  private func emit(_ level: OSLogType, _ message: String) {
    let time = Date()
    let zid = String(ZUID.create().text.prefix(9))
    let line = "[VA\(Self.elapsedText(at: time))-\(zid)] \(message)"
    logger.log(level: level, "\(line, privacy: .public)")
  }

  /// Logs a debug message, with the tag.
  /// - Parameter message: text to log.
  public func debug(_ message: String) {
    emit(.debug, message)
  }

  /// Logs an info message, with the tag.
  /// - Parameter message: text to log.
  public func info(_ message: String) {
    emit(.info, message)
  }

  /// Logs a notice, with the tag.
  /// - Parameter message: text to log.
  public func notice(_ message: String) {
    emit(.default, message)
  }

  /// Logs an error, with the tag.
  /// - Parameter message: text to log.
  public func error(_ message: String) {
    emit(.error, message)
  }

  /// Logs a fault, with the tag.
  /// - Parameter message: text to log.
  public func fault(_ message: String) {
    emit(.fault, message)
  }
}
