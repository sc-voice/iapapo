//
//  ImportProject.swift
//  VA
//
//  ECA prototype: File menu → Import Project → confirm the stored git identity
//  (asked once) → create the SR in iCloud Drive → Snapshot.initialize(host:,
//  author:).
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import VACore

/// The branded iCloud folder hierarchy (ECAB2). Created on demand, only when absent.
enum SnapshotLocation {
  /// The iCloud container's Documents directory for this app. With the
  /// ubiquity-container-identifiers entitlement and NSUbiquitousContainers
  /// (IsDocumentScopePublic = true, name "IaPapo"), it is the user-visible
  /// "IaPapo" folder at the root of iCloud Drive. Returns nil when iCloud is
  /// unavailable. Not the sandbox Documents directory, which is app-private.
  static func iCloudRoot() -> URL? {
    FileManager.default.url(
      forUbiquityContainerIdentifier: "iCloud.net.sc-voice.VA")?
      .appendingPathComponent("Documents", isDirectory: true)
  }

  /// `Snapshots` under the iCloud container root (ECAB2: the branded hierarchy is
  /// `IaPapo/Snapshots` — the container itself is the "IaPapo" part).
  static func snapshotsFolder() throws -> URL {
    guard let root = iCloudRoot() else {
      throw ImportProjectError.iCloudUnavailable
    }
    let folder = root.appendingPathComponent("Snapshots", isDirectory: true)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true)
    return folder
  }
}

/// Plain-language errors for the import flow.
enum ImportProjectError: Error, CustomStringConvertible {
  case iCloudUnavailable
  case snapshotsUnavailable

  var description: String {
    switch self {
    case .iCloudUnavailable:
      "iCloud Drive is unavailable. Sign in to iCloud in System Settings, then try again."
    case .snapshotsUnavailable:
      "The IaPapo/Snapshots folder could not be created in iCloud Drive."
    }
  }
}

/// Drives the ECA prototype flow. Owned by the app as a singleton (like appSettings).
@MainActor
@Observable
final class ImportProject {
  /// True while the folder picker is presented.
  var presentingPicker = false
  /// The host URL whose SR name needs confirmation (default name is taken).
  var pendingHost: URL?
  /// The author recorded in the SR, kept while the rename sheet is shown.
  var pendingAuthor: String?
  /// The host URL whose git identity needs confirmation (not stored yet).
  var pendingIdentityHost: URL?
  /// The identity prefilled from the host's reflog, if any.
  var pendingIdentityPrefill: (name: String, email: String)?
  /// Plain-language error or success message shown in an alert.
  var message: String?
  /// The File menu trigger.
  func presentPicker() {
    presentingPicker = true
    VALogger.log.info("import: picker presented")
  }

  /// Called from the folder picker.
  func handleHostSelection(_ result: Result<URL, Error>) {
    guard case .success(let host) = result else { return }
    VALogger.log.info("import: host selected \(host.path)")
    guard host.startAccessingSecurityScopedResource() else {
      message = "Could not access the selected folder."
      VALogger.log.error("import: cannot access selected folder \(host.path)")
      return
    }

    let author = UserDefaultsSettings().gitAuthor
    guard let author else {
      // Not stored yet: ask once, then continue. The security-scoped access
      // stays alive for the identity sheet.
      pendingIdentityHost = host
      pendingIdentityPrefill = Self.prefillIdentity(from: host)
      return
    }
    proceedWithImport(host: host, author: author)
  }

  /// Validates the host, then creates the SR — or offers the rename sheet
  /// when the default name is taken.
  private func proceedWithImport(host: URL, author: String) {
    do {
      let snapshots = try SnapshotLocation.snapshotsFolder()
      let hostPath = host.standardizedFileURL.path

      if let existing = findImportedHost(in: snapshots, host: hostPath) {
        host.stopAccessingSecurityScopedResource()
        message = "This project is already imported as “\(existing)”."
        VALogger.log.info("import: already imported as “\(existing)”")
        return
      }

      let suggested = host.lastPathComponent
      let sr = snapshots.appendingPathComponent(suggested, isDirectory: true)
      if FileManager.default.fileExists(atPath: sr.path) {
        // Name taken: offer a different one (ECAB3) instead of refusing.
        // The security-scoped access stays alive for the naming sheet.
        pendingAuthor = author
        pendingHost = host
        VALogger.log.info(
          "import: default name “\(suggested)” taken, offering rename",
        )
        return
      }
      try createSnapshot(
        host: host, snapshots: snapshots, name: suggested, author: author,
      )
      host.stopAccessingSecurityScopedResource()
    } catch {
      host.stopAccessingSecurityScopedResource()
      message = plainMessage(for: error)
      VALogger.log.error("import: failed: \(error)")
    }
  }

  /// Called by the naming sheet.
  func confirmName(_ name: String) {
    guard let host = pendingHost else { return }
    pendingHost = nil
    let author = pendingAuthor ?? UserDefaultsSettings().gitAuthor
    pendingAuthor = nil
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/") else {
      host.stopAccessingSecurityScopedResource()
      VALogger.log.error("import: invalid rename target “\(name)”")
      message = "Enter a folder name that is not empty and contains no “/”."
      return
    }
    guard let author else {
      host.stopAccessingSecurityScopedResource()
      message = "Set the git identity in Settings, then import again."
      return
    }
    do {
      let snapshots = try SnapshotLocation.snapshotsFolder()
      try createSnapshot(
        host: host, snapshots: snapshots, name: trimmed, author: author,
      )
    } catch {
      message = plainMessage(for: error)
      VALogger.log.error("import: rename-create failed: \(error)")
    }
    host.stopAccessingSecurityScopedResource()
  }

  /// Called when the naming sheet is cancelled.
  func cancelName() {
    pendingHost?.stopAccessingSecurityScopedResource()
    VALogger.log.debug("import: rename cancelled")
    pendingHost = nil
    pendingAuthor = nil
  }

  /// Called by the identity sheet: stores the identity once, then
  /// continues the import.
  func confirmIdentity(name: String, email: String) {
    guard let host = pendingIdentityHost else { return }
    pendingIdentityHost = nil
    pendingIdentityPrefill = nil
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty, trimmedEmail.contains("@") else {
      host.stopAccessingSecurityScopedResource()
      VALogger.log.error("import: invalid identity")
      message = "Enter a name and an email to use as the snapshot author."
      return
    }
    UserDefaults.standard.set(
      trimmedName, forKey: UserDefaultsSettings.gitUserNameKey,
    )
    UserDefaults.standard.set(
      trimmedEmail, forKey: UserDefaultsSettings.gitUserEmailKey,
    )
    VALogger.log.info("import: identity stored")
    proceedWithImport(host: host, author: "\(trimmedName) <\(trimmedEmail)>")
  }

  /// Called when the identity sheet is cancelled.
  func cancelIdentity() {
    pendingIdentityHost?.stopAccessingSecurityScopedResource()
    VALogger.log.debug("import: identity cancelled")
    pendingIdentityHost = nil
    pendingIdentityPrefill = nil
  }

  /// Reads the host's reflog (`.git/logs/HEAD`) last entry and splits its
  /// author (`Name <email>`). Returns nil when the reflog is missing or
  /// unparseable.
  private static func prefillIdentity(
    from host: URL,
  ) -> (name: String, email: String)? {
    let reflog = host.appendingPathComponent(".git/logs/HEAD")
    guard let text = try? String(contentsOf: reflog, encoding: .utf8) else {
      return nil
    }
    let lines = text.split(separator: "\n").map(String.init)
      .filter { !$0.isEmpty }
    guard let lastLine = lines.last else { return nil }
    // `<old> <new> <Name <email>> <epoch> <tz>\t<message>`
    guard let regex = try? NSRegularExpression(
      pattern: #"^\S+ \S+ (.+?) (\d{10}) [+-]\d{4}\t"#,
    ) else { return nil }
    let range = NSRange(lastLine.startIndex ..< lastLine.endIndex, in: lastLine)
    guard let match = regex.firstMatch(in: lastLine, range: range),
          let authorRange = Range(match.range(at: 1), in: lastLine)
    else { return nil }
    let author = String(lastLine[authorRange])
    guard let lt = author.range(of: " <"),
          let gt = author.range(of: ">", options: .backwards)
    else { return nil }
    let name = String(author[..<lt.lowerBound])
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let email = String(author[lt.upperBound ..< gt.lowerBound])
    guard !name.isEmpty, !email.isEmpty else { return nil }
    return (name: name, email: email)
  }

  /// Name of the SR already holding this host, if any.
  private func findImportedHost(in snapshots: URL, host: String) -> String? {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(atPath: snapshots.path) else { return nil }
    for entry in entries {
      let baseJSON = snapshots
        .appendingPathComponent(entry, isDirectory: true)
        .appendingPathComponent(".snapshot", isDirectory: true)
        .appendingPathComponent("base.json")
      guard let data = try? Data(contentsOf: baseJSON),
            let state = try? JSONDecoder().decode(BaseJSON.self, from: data)
      else { continue }
      if URL(fileURLWithPath: state.host).standardizedFileURL.path == host {
        return entry
      }
    }
    return nil
  }

  /// Creates `<SR>` and initializes it from the host. Throws on failure.
  private func createSnapshot(
    host: URL, snapshots: URL, name: String, author: String,
  ) throws {
    let sr = snapshots.appendingPathComponent(name, isDirectory: true)
    let snapshot = Snapshot(root: sr)
    VALogger.log.info("import: initializing snapshot from \(host.path)")
    try snapshot.initialize(host: host, author: author)
    VALogger.log.info("import: snapshot initialized at \(sr.path)")
    message = "Snapshot created at \(sr.path)"
  }

  /// Plain-language message for any failure.
  private func plainMessage(for error: Error) -> String {
    if let description = (error as? LocalizedError)?.errorDescription {
      return description
    }
    if let custom = error as? CustomStringConvertible {
      return custom.description
    }
    return error.localizedDescription
  }

  /// Mirror of `SnapshotState` (base.json); the library does not export it.
  private struct BaseJSON: Codable {
    let host: String
  }
}

/// The app's import-flow singleton.
@MainActor let importProject = ImportProject()
