import SwiftUI
import VACore

/// One credited source, read from `attribution.json` in the app bundle. Its
/// fields follow `media/attribution.json`, the file that is copied into the
/// app.
struct Attribution: Codable, Identifiable, Equatable {
  let file: String
  let title: String
  let creator: String
  let source: String
  let license: String
  let licenseURL: String
  let changes: String
  /// Full license text, when the license requires it to be shown.
  let notice: String?

  var id: String { file + title }

  enum CodingKeys: String, CodingKey {
    case file, title, creator, source, license, changes, notice
    case licenseURL = "license_url"
  }

  /// Reads every entry in the bundled `attribution.json`. Returns none, and
  /// logs,
  /// when the file is missing or unreadable.
  /// - Returns: the credited sources, in file order.
  static func load() -> [Attribution] {
    guard let url = Bundle.main.url(
      forResource: "attribution",
      withExtension: "json",
    ) else {
      VALogger.log.error("attribution.json missing from bundle")
      return []
    }
    do {
      let data = try Data(contentsOf: url)
      return try JSONDecoder().decode([Attribution].self, from: data)
    } catch {
      VALogger.log
        .error("attribution.json unreadable: \(error.localizedDescription)")
      return []
    }
  }
}

/// One credited source: its title, creator, license, source link, and license
/// text when present.
struct AttributionRow: View {
  let entry: Attribution

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(entry.title)
        .font(.footnote)
      Text("\(entry.creator) · \(entry.license)")
        .font(.caption)
        .foregroundStyle(.secondary)
      if let url = URL(string: entry.source) {
        Link("Source", destination: url)
          .font(.caption)
      }
      if let notice = entry.notice {
        DisclosureGroup("License text") {
          Text(notice)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        .font(.caption)
      }
    }
  }
}
