import Foundation
import NaturalLanguage

/// A lemmatizer that normalizes text to base word forms.
///
/// Multi-lingual design, English-only implementation:
/// - The constructor accepts a standard language code (ISO 639-1, e.g. `"en"`)
///   and maps it internally to whatever `NLLanguage` the NaturalLanguage
///   framework needs. Only `"en"` is mapped; every other code takes the
///   explicit identity fallback (the cleaned words pass through unchanged).
/// - Word-by-word, context-free lemmatization (consistent and cache-friendly).
/// - `lemmatizeForSqlData` returns the space-padded stream the `lemmas` search
///   column is matched against.
/// - In-memory cache; a JSONL file cache is used when a `cacheDir` is given.
///   Identity mappings are skipped in the saved cache.
///
/// Keep one instance per language and reuse it across texts: the in-memory
/// cache is what makes repeat lemmatization cheap, and a new instance starts
/// cold. Call `saveCache()` after a batch to persist new entries.
///
/// See `doc/07XKsd-Graph-Search-with-Lemmas.md`.
public struct Lemmatizer: Sendable {
  private let lang: String
  private let nlLanguage: NLLanguage?
  private let cacheFilePath: String?
  private let cachingEnabled: Bool

  private var wordLemmaCache: [String: String] = [:]
  /// - Parameters:
  ///   - lang: Standard language code (ISO 639-1). Only `"en"` is mapped;
  ///     anything else uses the explicit identity fallback.
  ///   - cacheDir: Directory for the per-language JSONL cache. `nil` disables
  ///     the file cache (in-memory caching still applies).
  ///   - cachingEnabled: Enables the in-memory cache and the file cache.
  public init(
    lang: String,
    cacheDir: String? = nil,
    cachingEnabled: Bool = true,
  ) {
    self.lang = lang
    self.nlLanguage = Self.nlLanguage(for: lang)
    self.cacheFilePath = cacheDir.map {
      Self.cacheFilePath(lang: lang, cacheDir: $0)
    }
    self.cachingEnabled = cachingEnabled
    if cachingEnabled, let path = self.cacheFilePath {
      loadCache(from: path)
    }
  }

  /// Cache file path for a language, e.g. `<cacheDir>/en-lemmas.json`.
  public static func cacheFilePath(lang: String, cacheDir: String) -> String {
    "\(cacheDir)/\(lang)-lemmas.json"
  }

  /// Loads the JSONL cache (`{"word":"lemma"}` per line). Errors are ignored:
  /// a missing or unreadable cache only means fewer cached entries.
  private mutating func loadCache(from path: String) {
    guard FileManager.default.fileExists(atPath: path),
      let content = try? String(contentsOfFile: path, encoding: .utf8)
    else { return }
    for line in content.split(separator: "\n", omittingEmptySubsequences: true) {
      guard let data = line.data(using: .utf8),
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: String]
      else { continue }
      for (word, lemma) in json {
        wordLemmaCache[word] = lemma
      }
    }
  }

  /// Writes the non-identity entries to the cache file (JSONL, sorted by
  /// word). Errors are ignored: the cache is an optimization, never a
  /// correctness requirement.
  public mutating func saveCache() {
    guard cachingEnabled, let path = cacheFilePath else { return }
    var lines: [String] = []
    for (word, lemma) in wordLemmaCache.sorted(by: { $0.key < $1.key }) {
      guard word != lemma else { continue }
      if let data = try? JSONSerialization.data(withJSONObject: [word: lemma]),
        let line = String(data: data, encoding: .utf8)
      {
        lines.append(line)
      }
    }
    let content = lines.joined(separator: "\n")
    do {
      let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
      try FileManager.default.createDirectory(
        atPath: dir,
        withIntermediateDirectories: true,
      )
      try content.write(toFile: path, atomically: true, encoding: .utf8)
    } catch {
      // Silently ignore cache save errors
    }
  }

  /// Maps a standard language code to the `NLLanguage` the tagger needs.
  /// Only English is mapped; every other code returns `nil` and takes the
  /// explicit identity fallback.
  private static func nlLanguage(for code: String) -> NLLanguage? {
    switch code {
    case "en": return .english
    default: return nil
    }
  }

  /// Lowercases, replaces anything that is not a Unicode letter, digit, or
  /// space with a space, collapses whitespace, trims — and applies NFC
  /// (composed) normalization, so composed and decomposed accents produce the
  /// same tokens.
  public func clean(_ text: String) -> String {
    let nfc = text.precomposedStringWithCanonicalMapping
    return nfc
      .lowercased()
      .replacingOccurrences(
        of: "[^\\p{L}0-9\\s]+",
        with: " ",
        options: .regularExpression,
      )
      .replacingOccurrences(
        of: "\\s+",
        with: " ",
        options: .regularExpression,
      )
      .trimmingCharacters(in: .whitespaces)
  }

  /// Lemmatizes `text` word-by-word into base word forms.
  ///
  /// For supported languages the tagger is used; for unsupported languages
  /// the cleaned words pass through unchanged (identity fallback).
  public mutating func lemmatize(_ text: String) -> [String] {
    let words = clean(text).split(separator: " ").map(String.init)
    guard let nlLanguage = nlLanguage else {
      // Explicit identity fallback: the cleaned words pass through unchanged.
      return words
    }
    // NLTagger is a class, so sharing one across copies would race. Creating
    // it lazily, once per call and only on the first cache miss, keeps cache
    // hits free of its ~130µs construction cost and shares no state.
    var tagger: NLTagger?
    var lemmas: [String] = []
    for word in words {
      if cachingEnabled, let cached = wordLemmaCache[word] {
        lemmas.append(cached)
        continue
      }
      let activeTagger = tagger ?? NLTagger(tagSchemes: [.lemma])
      tagger = activeTagger
      var lemma = word
      activeTagger.string = word
      activeTagger.setLanguage(nlLanguage, range: word.startIndex ..< word.endIndex)
      activeTagger.enumerateTags(
        in: word.startIndex ..< word.endIndex,
        unit: .word,
        scheme: .lemma,
        options: [.omitPunctuation, .omitWhitespace],
      ) { tag, _ in
        if let tag, !tag.rawValue.isEmpty {
          lemma = tag.rawValue
        }
        return true
      }
      lemma = lemma.lowercased()
      if cachingEnabled {
        wordLemmaCache[word] = lemma
      }
      lemmas.append(lemma)
    }
    return lemmas
  }

  /// Lemmatizes `text` and returns the space-padded stream for the `lemmas`
  /// search column: `" lemma1 lemma2 ... lemman "`.
  public mutating func lemmatizeForSqlData(_ text: String) -> String {
    let lemmas = lemmatize(text)
    guard !lemmas.isEmpty else { return " " }
    return " " + lemmas.joined(separator: " ") + " "
  }
}
