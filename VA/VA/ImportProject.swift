//
//  ImportProject.swift
//  VA
//
//  ECA prototype: File menu → Import Project → folder picker → validate host
//  → create the SR in iCloud Drive → Snapshot.initialize(host:).
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import VACore

/// The branded iCloud folder hierarchy (ECAB2). Created on demand, only when absent.
enum SnapshotLocation {
  /// The iCloud container root for this app. With the ubiquity-container-identifiers
  /// entitlement and NSUbiquitousContainers (IsDocumentScopePublic = true,
  /// name "IaPapo"), the app's Documents directory IS the user-visible "IaPapo"
  /// folder at the root of iCloud Drive.
  static func iCloudRoot() -> URL? {
    try? FileManager.default.url(
      for: .documentDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true)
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
        pendingHost = host
        return
        VALogger.log.info("import: default name “\(suggested)” taken, offering rename")
      }
      try createSnapshot(host: host, snapshots: snapshots, name: suggested)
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
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("/") else {
      host.stopAccessingSecurityScopedResource()
      VALogger.log.error("import: invalid rename target “\(name)”")
      message = "Enter a folder name that is not empty and contains no “/”."
      return
    }
    do {
      let snapshots = try SnapshotLocation.snapshotsFolder()
      try createSnapshot(host: host, snapshots: snapshots, name: trimmed)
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
  private func createSnapshot(host: URL, snapshots: URL, name: String) throws {
    let sr = snapshots.appendingPathComponent(name, isDirectory: true)
    let snapshot = Snapshot(root: sr)
    VALogger.log.info("import: initializing snapshot from \(host.path)")
    try snapshot.initialize(host: host)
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
