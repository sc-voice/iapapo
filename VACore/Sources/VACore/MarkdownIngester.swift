import CryptoKit
import Foundation

/// Errors thrown by the ingester.
public enum MarkdownIngesterError: Error, Equatable {
  /// The file could not be read.
  case unreadableFile(String)
  /// The file has no `---` front-matter fences.
  case missingFrontMatter
  /// The front matter has a line that is not a flat `key: value` pair.
  case malformedFrontMatter(String)
  /// A required front-matter key is missing or empty.
  case missingField(String)
  /// The `zuid` front-matter value is not a valid ZUID.
  case invalidZUID(String)
}

/// Ingests a Markdown document into a `Node`.
///
/// The mapping (doc/07XN1j-ChatTurns-and-Provenance.md, "Self-validation"):
/// - `zuid` and `slug` come from the doc's front matter.
/// - `labels` are `["Markdown", "Artifact"]`.
/// - `lemmas` are empty — the lemmatizer is not built yet, and the store
///   never lemmatizes; the caller computes lemmas. Until the lemmatizer
///   exists, search cannot match this node.
/// - `data` carries `contentRef` (the path as passed), `contentHash`
///   (SHA-256 of the file contents, lowercase hex), `stale` (false —
///   freshly derived), `name` (the first `# ` heading, or the slug's title
///   part), `summary` (the front-matter `description`), and `updated`
///   when present.
public struct MarkdownIngester: Sendable {
  public init() {}

  /// Ingests the Markdown file at `path` into a `Node`.
  ///
  /// - Parameter path: the file path; also stored as `data["contentRef"]`.
  /// - Throws: `MarkdownIngesterError` if the file cannot be read or its
  ///   front matter is unusable.
  public func ingest(_ path: String) throws -> Node {
    let url = URL(fileURLWithPath: path)
    let bytes: Data
    do {
      bytes = try Data(contentsOf: url)
    } catch {
      throw MarkdownIngesterError.unreadableFile(path)
    }
    let text = String(decoding: bytes, as: UTF8.self)
    let (fields, body) = try FrontMatter.parse(text)
    guard let zuidText = fields["zuid"], !zuidText.isEmpty else {
      throw MarkdownIngesterError.missingField("zuid")
    }
    guard let slug = fields["slug"], !slug.isEmpty else {
      throw MarkdownIngesterError.missingField("slug")
    }
    let zuid: ZUID
    do {
      zuid = try ZUID.fromString(zuidText)
    } catch {
      throw MarkdownIngesterError.invalidZUID(zuidText)
    }
    let contentHash = SHA256.hash(data: bytes)
      .compactMap { String(format: "%02x", $0) }
      .joined()
    let name = heading(from: body) ?? slugTitle(from: slug)
    var data: [String: JSONValue] = [
      "contentRef": .string(path),
      "contentHash": .string(contentHash),
      "stale": .bool(false),
      "name": .string(name),
      "summary": .string(fields["description"] ?? ""),
    ]
    if let updated = fields["updated"], !updated.isEmpty {
      data["updated"] = .string(updated)
    }
    return Node(
      zuid: zuid,
      labels: ["Markdown", "Artifact"],
      slug: slug,
      lemmas: "",
      data: data,
    )
  }

  /// The first `# ` heading in the body, if any.
  private func heading(from body: String) -> String? {
    for line in body.split(separator: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("# ") {
        let title = String(trimmed.dropFirst(2))
          .trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
      }
    }
    return nil
  }

  /// The title part of a slug, e.g. `07XN1j-ChatTurns-and-Provenance` →
  /// `ChatTurns and Provenance`.
  private func slugTitle(from slug: String) -> String {
    let title = slug.split(separator: "-", maxSplits: 1).last
      .map(String.init) ?? slug
    return title.replacingOccurrences(of: "-", with: " ")
  }
}

/// A minimal parser for the flat `key: value` front matter the docs carry.
/// Values may be double-quoted or bare (e.g. a date).
private enum FrontMatter {
  /// Splits `text` into its front-matter fields and body.
  ///
  /// - Throws: `missingFrontMatter` if there are no `---` fences, or
  ///   `malformedFrontMatter` if a non-empty line is not a flat pair.
  static func parse(
    _ text: String,
  ) throws -> (fields: [String: String], body: String) {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)
    guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
      throw MarkdownIngesterError.missingFrontMatter
    }
    var fence = 1
    while fence < lines.count,
          lines[fence].trimmingCharacters(in: .whitespaces) != "---"
    {
      fence += 1
    }
    guard fence < lines.count else {
      throw MarkdownIngesterError.missingFrontMatter
    }
    var fields: [String: String] = [:]
    for line in lines[1 ..< fence] {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { continue }
      guard let colon = trimmed.firstIndex(of: ":") else {
        throw MarkdownIngesterError.malformedFrontMatter(trimmed)
      }
      let key = String(trimmed[..<colon])
        .trimmingCharacters(in: .whitespaces)
      var value = String(trimmed[trimmed.index(after: colon)...])
        .trimmingCharacters(in: .whitespaces)
      if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
        value = String(value.dropFirst().dropLast())
      }
      guard !key.isEmpty else {
        throw MarkdownIngesterError.malformedFrontMatter(trimmed)
      }
      fields[key] = value
    }
    let body = lines[(fence + 1)...].joined(separator: "\n")
    return (fields, body)
  }
}
